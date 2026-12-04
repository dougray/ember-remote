import Foundation

/// One ADB protocol message: a 24-byte little-endian header and its payload.
struct ADBMessage: Equatable, Sendable {
    enum Command: UInt32, Sendable {
        case cnxn = 0x4e58_4e43, auth = 0x4854_5541, open = 0x4e45_504f,
             okay = 0x5941_4b4f, wrte = 0x4554_5257, clse = 0x4553_4c43
        // sync and TLS messages adbd may send but Ember never uses
        case sync = 0x434e_5953, stls = 0x534c_5453
    }

    /// Far above adbd's 256 KB maxdata; anything bigger is a broken stream.
    static let maxPayload = 1 << 20

    let command: Command
    let arg0: UInt32
    let arg1: UInt32
    let payload: Data

    func encoded() -> Data {
        var d = Data(capacity: 24 + payload.count)
        for w in [command.rawValue, arg0, arg1, UInt32(payload.count), checksum, command.rawValue ^ 0xFFFF_FFFF] {
            withUnsafeBytes(of: w.littleEndian) { d.append(contentsOf: $0) }
        }
        d.append(payload)
        return d
    }

    private var checksum: UInt32 { payload.reduce(UInt32(0)) { $0 &+ UInt32($1) } }

    /// Takes one whole message off the front of `buffer`; nil (and nothing
    /// taken) while it's incomplete.
    static func decode(_ buffer: inout Data) throws -> ADBMessage? {
        guard buffer.count >= 24 else { return nil }
        let start = buffer.startIndex
        func word(_ i: Int) -> UInt32 {
            var w: UInt32 = 0
            for b in 0..<4 { w |= UInt32(buffer[start + i + b]) << (8 * b) }
            return w
        }
        let raw = word(0), length = Int(word(12))
        guard word(20) == raw ^ 0xFFFF_FFFF else { throw ADBError.failed("ADB: bad message header") }
        guard let command = Command(rawValue: raw) else { throw ADBError.failed("ADB: unknown message") }
        guard length <= maxPayload else { throw ADBError.failed("ADB: message too large") }
        guard buffer.count >= 24 + length else { return nil }
        let m = ADBMessage(command: command, arg0: word(4), arg1: word(8),
                           payload: Data(buffer[(start + 24)..<(start + 24 + length)]))
        buffer = Data(buffer[(start + 24 + length)...])
        return m
    }
}
