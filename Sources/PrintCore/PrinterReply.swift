/// FF01 notifications can split a line. The ITPP129 terminates status with CR or CRLF.
public struct PrinterReply {
    public enum Event: Equatable { case printing, done, problem(String) }
    private var buffer = [UInt8]()
    public init() {}

    public mutating func consume(_ bytes: some Sequence<UInt8>) -> [Event] {
        var events: [Event] = []
        for byte in bytes {
            if byte == 13 || byte == 10 {
                let line = String(decoding: buffer, as: UTF8.self)
                buffer.removeAll(keepingCapacity: true)
                switch line {
                case "SSSGETPRINTING:DOING": events.append(.printing)
                case "SSSGETPRINTING:DONE": events.append(.done)
                case "SSSGETPAPER:JAM": events.append(.problem("Paper jam"))
                default: break
                }
            } else {
                if buffer.count == 256 { buffer.removeAll(keepingCapacity: true) }
                buffer.append(byte)
            }
        }
        return events
    }
}
