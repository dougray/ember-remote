import Foundation
import Testing
@testable import EmberCore

struct WireVector {
    let name: String; let message: WireMessage; let bytes: Data

    static func all() -> [WireVector] {
        Fixture.text("wire-vectors.txt").split(whereSeparator: \.isNewline).compactMap { line in
            guard !line.hasPrefix("#") else { return nil }
            let f = line.split(separator: " ").map(String.init)
            return WireVector(name: f[0],
                              message: WireMessage(type: WireType(rawValue: UInt8(f[1], radix: 16)!)!,
                                                   ptsMicros: UInt64(f[2])!, payload: f[3] == "-" ? Data() : Data(hex: f[3])),
                              bytes: Data(hex: f[4]))
        }
    }
}

extension Data {
    init(hex: String) {
        self.init(stride(from: 0, to: hex.count, by: 2).map {
            UInt8(hex[hex.index(hex.startIndex, offsetBy: $0)..<hex.index(hex.startIndex, offsetBy: $0 + 2)], radix: 16)!
        })
    }
}

@Suite struct WireTests {
    @Test func encodeMatchesVectors() {
        let vectors = WireVector.all()
        #expect(vectors.count == 5)
        for v in vectors { #expect(Wire.encode(v.message) == v.bytes, "\(v.name)") }
    }

    @Test func decodeRoundTrip() throws {
        var d = WireDecoder()
        let all = WireVector.all()
        #expect(try d.feed(all.map(\.bytes).reduce(Data(), +)) == all.map(\.message))
    }

    @Test func decodeSplitAcrossChunks() throws {
        var d = WireDecoder()
        let all = WireVector.all()
        let joined = all.map(\.bytes).reduce(Data(), +)
        var out: [WireMessage] = []
        for b in joined { out += try d.feed(Data([b])) }
        #expect(out == all.map(\.message))
    }

    @Test func unknownTypeThrows() {
        var d = WireDecoder()
        #expect(throws: WireError.unknownType(0x7E)) { try d.feed(Data([0x7E] + [UInt8](repeating: 0, count: 12))) }
    }

    @Test func oversizeThrows() {
        var d = WireDecoder()
        var header = Data([0x11]) + Data(count: 8)
        header.append(contentsOf: [0x00, 0x90, 0x00, 0x00])  // 9 MB
        #expect(throws: WireError.tooLarge(9 << 20)) { try d.feed(header) }
    }

    @Test func helloJSONMatchesVector() throws {
        let hello = Hello(version: 1, name: "tv.example", maxWidth: 1920, maxHeight: 1080, hevc: false)
        let vector = WireVector.all().first { $0.name == "hello" }!
        #expect(try Hello.encode(hello) == vector.message.payload)
        #expect(try Hello.decode(vector.message.payload) == hello)
    }
}
