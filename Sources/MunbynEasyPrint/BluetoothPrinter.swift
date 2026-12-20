// Modified by dteh on 2026-12-20 for ITPP129 Print, based on Munbyn Easy Print by Austin Blade (GPL-2.0-or-later).
import CoreBluetooth
import Foundation
import Observation
import PrintCore

enum PrinterError: LocalizedError {
    case unavailable(String)
    case interrupted(String)
    var errorDescription: String? {
        switch self {
        case .unavailable(let reason): return reason
        case .interrupted(let reason): return "Transfer stopped (\(reason)). Check the label before retrying."
        }
    }
}

/// The QR380A-ITPP129 advertises FEE7 but provides its TSPL stream on FF00.
/// Core Bluetooth delivers all peripheral and manager callbacks on the main queue.
@MainActor @Observable
final class BluetoothPrinter: NSObject {
    enum Status { case starting, bluetoothOff, unauthorized, notSelected, idle, connecting, ready, sending }
    struct Discovered: Identifiable {
        let id: String
        let name: String
        let rssi: Int
    }
    struct Link {
        let mtu: Int
    }
    private(set) var status: Status = .starting
    private(set) var discovered: [Discovered] = []
    private(set) var isScanning = false
    private(set) var link: Link?
    private(set) var log: [String] = []
    private(set) var savedName = UserDefaults.standard.string(forKey: SettingsKey.printerName)
    private(set) var savedID = UserDefaults.standard.string(forKey: SettingsKey.printerID)
    private(set) var lastError: String?

    @ObservationIgnored private var central: CBCentralManager!
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var tx: CBCharacteristic?
    @ObservationIgnored private var scanTimer: Task<Void, Never>?
    @ObservationIgnored private var idleTimer: Task<Void, Never>?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private var connections: [CheckedContinuation<Void, Error>] = []
    @ObservationIgnored private var write: CheckedContinuation<Void, Error>?
    @ObservationIgnored private var replies = PrinterReply()
    @ObservationIgnored private var result: PrinterReply.Event?
    private let service = CBUUID(string: "FF00")
    private let dataOut = CBUUID(string: "FF02")
    private let dataIn = CBUUID(string: "FF01")

    init(demo: Bool = false) {
        super.init()
        if !demo { central = CBCentralManager(delegate: self, queue: .main) }
    }

    private func note(_ line: String) {
        log.append("\(Date().formatted(date: .omitted, time: .standard))  \(line)")
        if log.count > 150 { log.removeFirst() }
        NSLog("ITPP129: %@", line)
    }

    private func updateStatus() {
        switch central.state {
        case .poweredOn: status = savedID == nil ? .notSelected : .idle
        case .unauthorized: status = .unauthorized
        case .unknown, .resetting: status = .starting
        default: status = .bluetoothOff
        }
    }

    func startScan() {
        guard central.state == .poweredOn, status != .sending, status != .connecting else { return }
        stopScan()
        discovered.removeAll()
        isScanning = true
        central.scanForPeripherals(withServices: nil)
        scanTimer = Task {
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { stopScan() }
        }
    }

    func stopScan() {
        scanTimer?.cancel()
        if central.state == .poweredOn { central.stopScan() }
        isScanning = false
    }

    func select(_ device: Discovered) {
        guard status != .sending, status != .connecting else { return }
        stopScan()
        if device.id != savedID { disconnect() }
        savedName = device.name
        savedID = device.id
        UserDefaults.standard.set(savedID, forKey: SettingsKey.printerID)
        UserDefaults.standard.set(savedName, forKey: SettingsKey.printerName)
        Task { try? await ensureReady(timeout: 20); scheduleIdleDisconnect() }
    }

    func forget() {
        guard status != .sending else { return }
        disconnect()
        savedName = nil
        savedID = nil
        UserDefaults.standard.removeObject(forKey: SettingsKey.printerID)
        UserDefaults.standard.removeObject(forKey: SettingsKey.printerName)
        updateStatus()
    }

    func disconnect() {
        guard status != .sending else { return }
        reset(nil)
    }

    private func reset(_ reason: String?) {
        deadline?.cancel()
        idleTimer?.cancel()
        let device = peripheral
        peripheral = nil
        device?.delegate = nil
        tx = nil
        link = nil
        if let device, central.state == .poweredOn, device.state != .disconnected {
            central.cancelPeripheralConnection(device)
        }
        lastError = reason
        note(reason ?? "Disconnected")
        updateStatus()
        let why = reason ?? "Disconnected"
        let pending = connections
        connections.removeAll()
        for c in pending { c.resume(throwing: PrinterError.unavailable(why)) }
        let w = write
        write = nil
        w?.resume(throwing: PrinterError.interrupted(why))
    }

    private func armTimeout(_ seconds: TimeInterval) {
        deadline?.cancel()
        deadline = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { reset("No response. Check power and disconnect other devices.") }
        }
    }

    func ensureReady(timeout: TimeInterval) async throws {
        idleTimer?.cancel()
        if status == .ready { return }
        guard central.state == .poweredOn else { throw PrinterError.unavailable("Check Bluetooth power and permission.") }
        guard let savedID, let id = UUID(uuidString: savedID) else {
            throw PrinterError.unavailable("Choose the ITPP129 in the menu bar.")
        }
        guard status != .sending else { throw PrinterError.unavailable("Printer busy.") }
        try await withCheckedThrowingContinuation { c in
            connections.append(c)
            guard connections.count == 1 else { return }
            stopScan()
            lastError = nil
            status = .connecting
            armTimeout(timeout)
            if let device = central.retrievePeripherals(withIdentifiers: [id]).first {
                connect(device)
            } else {
                // Reacquire only the selected peripheral, even if others share its name.
                central.scanForPeripherals(withServices: nil)
            }
        }
    }

    private func connect(_ device: CBPeripheral) {
        central.stopScan()
        peripheral = device
        device.delegate = self
        note("Connecting to \(savedName ?? "ITPP129")")
        central.connect(device)
    }

    private func ready(_ device: CBPeripheral) {
        deadline?.cancel()
        // Stay within one ATT packet even if the API supports long writes.
        let size = min(180, device.maximumWriteValueLength(for: .withoutResponse),
                       device.maximumWriteValueLength(for: .withResponse))
        guard size > 0 else { reset("Invalid Bluetooth packet size"); return }
        link = Link(mtu: size)
        status = .ready
        note("Connected over BLE FF00/FF02 · \(size) bytes per write")
        let pending = connections
        connections.removeAll()
        pending.forEach { $0.resume() }
        scheduleIdleDisconnect()
    }

    /// Keep one acknowledged write outstanding. Never replay a partially sent job.
    func send(_ bytes: [UInt8], waitForPrint: Bool, progress: @escaping (Double) -> Void) async throws -> Bool {
        guard status == .ready, let device = peripheral, let tx, let link else {
            throw PrinterError.interrupted("Disconnected")
        }
        idleTimer?.cancel()
        status = .sending
        replies = PrinterReply()
        result = nil
        defer { if status == .sending { status = .ready } }
        note("Sending \(bytes.count) bytes")
        var offset = 0
        while offset < bytes.count {
            guard device === peripheral, device.state == .connected else {
                reset("Link lost")
                throw PrinterError.interrupted("Link lost")
            }
            let end = min(offset + link.mtu, bytes.count)
            let packet = Data(bytes[offset..<end])
            try await withCheckedThrowingContinuation { c in
                write = c
                armTimeout(10)
                device.writeValue(packet, for: tx, type: .withResponse)
            }
            offset = end
            progress(Double(offset) / Double(bytes.count))
        }
        note("All \(bytes.count) bytes acknowledged by Bluetooth")
        guard waitForPrint else { return false }
        // A write acknowledgement only proves arrival at the BLE module. Wait
        // for the printer too. Never re-send on a missing completion report.
        let limit = ContinuousClock.now.advanced(by: .seconds(20))
        while ContinuousClock.now < limit {
            switch result {
            case .done: return true
            case .problem(let why): throw PrinterError.interrupted(why)
            default: break
            }
            guard peripheral === device else { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        note("Sent without a print completion report")
        return false
    }

    func scheduleIdleDisconnect() {
        idleTimer?.cancel()
        guard status == .ready, !UserDefaults.standard.bool(forKey: SettingsKey.keepConnected) else { return }
        idleTimer = Task {
            try? await Task.sleep(for: .seconds(45))
            if !Task.isCancelled, status == .ready { disconnect() }
        }
    }
}

extension BluetoothPrinter: @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn {
            stopScan()
            reset("Bluetooth unavailable. Check System Settings.")
            return
        }
        lastError = nil
        updateStatus()
        if savedID != nil { Task { try? await ensureReady(timeout: 20) } }
    }

    func centralManager(_ central: CBCentralManager, didDiscover device: CBPeripheral,
                        advertisementData data: [String: Any], rssi: NSNumber) {
        let id = device.identifier.uuidString
        if status == .connecting, peripheral == nil, id == savedID { connect(device); return }
        let name = (data[CBAdvertisementDataLocalNameKey] as? String) ?? device.name ?? ""
        guard isScanning, name.uppercased().contains("ITPP129"),
              !discovered.contains(where: { $0.id == id }) else { return }
        discovered.append(Discovered(id: id, name: name, rssi: rssi.intValue))
    }

    func centralManager(_ central: CBCentralManager, didConnect device: CBPeripheral) {
        guard device === peripheral else { return }
        device.discoverServices([service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect device: CBPeripheral, error: Error?) {
        if device === peripheral { reset(error?.localizedDescription ?? "Connection failed") }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral device: CBPeripheral, error: Error?) {
        if device === peripheral { reset(error?.localizedDescription ?? "Printer disconnected") }
    }

    func peripheral(_ device: CBPeripheral, didDiscoverServices error: Error?) {
        guard device === peripheral else { return }
        guard let found = device.services?.first(where: { $0.uuid == service }), error == nil else {
            reset(error?.localizedDescription ?? "Missing FF00 print service"); return
        }
        device.discoverCharacteristics([dataOut, dataIn], for: found)
    }

    func peripheral(_ device: CBPeripheral, didDiscoverCharacteristicsFor found: CBService, error: Error?) {
        guard device === peripheral else { return }
        let chars = found.characteristics ?? []
        guard let data = chars.first(where: { $0.uuid == dataOut && $0.properties.contains(.write) }), error == nil else {
            reset(error?.localizedDescription ?? "Missing FF02 print channel"); return
        }
        tx = data
        if let rx = chars.first(where: { $0.uuid == dataIn && $0.properties.contains(.notify) }) {
            device.setNotifyValue(true, for: rx)
        } else { ready(device) }
    }

    func peripheral(_ device: CBPeripheral, didUpdateNotificationStateFor char: CBCharacteristic, error: Error?) {
        guard device === peripheral, status == .connecting else { return }
        if let error { note("Status notifications unavailable: \(error.localizedDescription)") }
        ready(device)
    }

    func peripheral(_ device: CBPeripheral, didUpdateValueFor char: CBCharacteristic, error: Error?) {
        guard device === peripheral, let data = char.value, error == nil else { return }
        for event in replies.consume(data) {
            note("Printer: \(event)")
            if status == .sending { result = event }
        }
    }

    func peripheral(_ device: CBPeripheral, didWriteValueFor char: CBCharacteristic, error: Error?) {
        guard device === peripheral, char === tx, let pending = write else { return }
        if let error { reset(error.localizedDescription); return }
        deadline?.cancel()
        write = nil
        pending.resume()
    }
}

#if DEBUG
extension BluetoothPrinter {
    func loadDemoState() {
        savedName = "QR380A-ITPP129-1234"
        status = .ready
        link = Link(mtu: 180)
    }
}
#endif
