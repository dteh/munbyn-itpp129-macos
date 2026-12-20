import AppKit
import CoreBluetooth
import IOBluetooth

func note(_ s: String) {
  print(s)
  fflush(stdout)
}
func match(_ name: String) -> Bool {
  name.uppercased().contains("ITPP129")
}
final class Probe: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate,
  IOBluetoothDeviceInquiryDelegate
{
  var manager: CBCentralManager!
  var inquiry: IOBluetoothDeviceInquiry?
  var targets: [CBPeripheral] = []
  var found = Set<UUID>()
  func start() { manager = CBCentralManager(delegate: self, queue: .main) }
  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    note("Bluetooth state \(central.state.rawValue)")
    guard central.state == .poweredOn else { return }
    central.scanForPeripherals(withServices: nil)
    for case let d as IOBluetoothDevice in IOBluetoothDevice.pairedDevices() ?? [] { report(d) }
    inquiry = IOBluetoothDeviceInquiry(delegate: self)
    inquiry?.inquiryLength = 12
    inquiry?.updateNewDeviceNames = true
    note("Classic inquiry \(inquiry?.start() ?? -1)")
    DispatchQueue.main.asyncAfter(deadline: .now() + 26) {
      note("Scan complete. BLE devices seen: \(self.found.count)")
      for p in self.targets { central.cancelPeripheralConnection(p) }
      exit(0)
    }
  }
  func report(_ d: IOBluetoothDevice) {
    guard let name = d.name, match(name) else { return }
    note("Classic \(name) \(d.addressString ?? "-") paired \(d.isPaired())")
  }
  func deviceInquiryDeviceFound(_ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!) {
    report(device)
  }
  func deviceInquiryDeviceNameUpdated(
    _ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!, devicesRemaining: UInt32
  ) { report(device) }
  func deviceInquiryComplete(_ sender: IOBluetoothDeviceInquiry!, error: IOReturn, aborted: Bool) {
    note("Classic complete \(error) \(sender.foundDevices()?.count ?? 0)")
    for case let d as IOBluetoothDevice in sender.foundDevices() ?? [] { report(d) }
  }
  func centralManager(
    _ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData a: [String: Any],
    rssi: NSNumber
  ) {
    found.insert(p.identifier)
    let name = (a[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
    guard match(name) else { return }
    note("BLE \(name) \(p.identifier)")
    guard !targets.contains(p) else { return }
    targets.append(p)
    p.delegate = self
    central.connect(p)
  }
  func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
    note("BLE connected")
    p.discoverServices(nil)
  }
  func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?)
  { note("BLE failed \(String(describing:error))") }
  func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
    for s in p.services ?? [] {
      note("service \(s.uuid)")
      p.discoverCharacteristics(nil, for: s)
    }
  }
  func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
    for c in s.characteristics ?? [] { note("\(s.uuid) \(c.uuid) flags \(c.properties.rawValue)") }
  }
}
let app = NSApplication.shared
let probe = Probe()
probe.start()
DispatchQueue.main.asyncAfter(deadline: .now() + 100) { exit(1) }
app.run()
