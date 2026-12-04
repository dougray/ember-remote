import Foundation
import Testing
@testable import EmberCore

@Suite struct ADBMessageTests {
    @Test func headerIsLittleEndianWithChecksumAndMagic() {
        let payload = Data("host::\0".utf8)
        let wire = ADBMessage(command: .cnxn, arg0: 0x0100_0001, arg1: 256 * 1024, payload: payload).encoded()
        func word(_ i: Int) -> UInt32 { wire.subdata(in: i..<(i + 4)).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian }
        #expect(wire.count == 24 + payload.count)
        #expect(word(0) == 0x4e58_4e43)
        #expect(word(4) == 0x0100_0001)
        #expect(word(8) == 256 * 1024)
        #expect(word(12) == UInt32(payload.count))
        #expect(word(16) == UInt32(payload.reduce(0) { $0 + Int($1) }))
        #expect(word(20) == 0x4e58_4e43 ^ 0xFFFF_FFFF)
    }

    @Test func roundTrips() throws {
        let m = ADBMessage(command: .wrte, arg0: 7, arg1: 9, payload: Data([1, 2, 3]))
        var buf = m.encoded() + ADBMessage(command: .okay, arg0: 1, arg1: 2, payload: Data()).encoded()
        #expect(try ADBMessage.decode(&buf) == m)
        #expect(try ADBMessage.decode(&buf)?.command == .okay)
        #expect(buf.isEmpty)
    }

    /// Half a message is "not yet", and nothing is consumed.
    @Test func incompleteIsNil() throws {
        let wire = ADBMessage(command: .wrte, arg0: 1, arg1: 1, payload: Data(repeating: 9, count: 100)).encoded()
        var half = wire.prefix(60)
        #expect(try ADBMessage.decode(&half) == nil)
        #expect(half.count == 60)
        var headerOnly = wire.prefix(10)
        #expect(try ADBMessage.decode(&headerOnly) == nil)
    }

    @Test func badMagicThrows() {
        var wire = ADBMessage(command: .okay, arg0: 1, arg1: 2, payload: Data()).encoded()
        wire[20] ^= 1
        #expect(throws: ADBError.self) { try ADBMessage.decode(&wire) }
    }

    @Test func unknownCommandThrows() {
        var wire = ADBMessage(command: .okay, arg0: 1, arg1: 2, payload: Data()).encoded()
        let bogus: UInt32 = 0x1234_5678
        wire.replaceSubrange(0..<4, with: withUnsafeBytes(of: bogus.littleEndian) { Data($0) })
        wire.replaceSubrange(20..<24, with: withUnsafeBytes(of: (bogus ^ 0xFFFF_FFFF).littleEndian) { Data($0) })
        #expect(throws: ADBError.self) { try ADBMessage.decode(&wire) }
    }
}
