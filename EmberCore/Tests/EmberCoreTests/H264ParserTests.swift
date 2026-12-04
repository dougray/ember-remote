import Foundation
import Testing
@testable import EmberCore

@Suite struct H264ParserTests {
    func parseAll(_ data: Data, chunk: Int) -> [NALUnit] {
        var p = H264Parser()
        var out: [NALUnit] = []
        var i = 0
        while i < data.count {
            out += p.feed(data.subdata(in: i..<min(i + chunk, data.count)))
            i += chunk
        }
        return out + p.flush()
    }

    @Test func splitsSampleClip() {
        let nals = parseAll(Fixture.data("sample.h264"), chunk: 1 << 20)
        #expect(nals.prefix(2).map(\.type) == [7, 8])
        #expect(nals.contains { $0.type == 5 })
        #expect(nals.allSatisfy { !$0.data.starts(with: [0, 0, 1]) })
    }

    @Test func chunkBoundariesDontMatter() {
        let data = Fixture.data("sample.h264")
        let whole = parseAll(data, chunk: 1 << 20)
        let tiny = parseAll(data, chunk: 7)
        #expect(tiny.map(\.data) == whole.map(\.data))
    }

    @Test func handlesThreeAndFourByteStartCodes() {
        let data = Data([0, 0, 0, 1, 0x67, 0xAA, 0, 0, 1, 0x68, 0xBB, 0, 0, 0, 1, 0x65, 0xCC])
        let nals = parseAll(data, chunk: 3)
        #expect(nals.map(\.type) == [7, 8, 5])
        #expect(nals.map(\.data) == [Data([0x67, 0xAA]), Data([0x68, 0xBB]), Data([0x65, 0xCC])])
    }
}
