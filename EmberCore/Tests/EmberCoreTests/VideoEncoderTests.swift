import CoreVideo
import Foundation
import Testing
@testable import EmberCore

final class FrameBox: @unchecked Sendable {
    private let lock = NSLock()
    private var frames: [(EncodedFrame, Date)] = []
    func add(_ f: EncodedFrame) { lock.withLock { frames.append((f, Date())) } }
    var all: [EncodedFrame] { lock.withLock { frames.map(\.0) } }
    var stamped: [(EncodedFrame, Date)] { lock.withLock { frames } }
}

/// A 1920×1080 BGRA frame with a white bar at column `x`.
func testFrame(_ x: Int, width: Int = 1920, height: Int = 1080) -> CVPixelBuffer {
    var pb: CVPixelBuffer?
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA,
                        [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
    let buf = pb!
    CVPixelBufferLockBaseAddress(buf, [])
    let base = CVPixelBufferGetBaseAddress(buf)!.assumingMemoryBound(to: UInt8.self)
    let row = CVPixelBufferGetBytesPerRow(buf)
    for y in 0..<height {
        let line = base + y * row
        memset(line, 0x20, width * 4)
        for c in max(0, x)..<min(width, x + 40) { (line + c * 4).initialize(repeating: 0xFF, count: 4) }
    }
    CVPixelBufferUnlockBaseAddress(buf, [])
    return buf
}

@Suite(.serialized) struct VideoEncoderTests {
    @Test func encodes1080pNoReordering() async throws {
        let box = FrameBox()
        let enc = try VideoEncoder(width: 1920, height: 1080) { box.add($0) }
        for i in 0..<30 {
            enc.encode(testFrame(i * 40), ptsMicros: UInt64(i) * 16_667)
            try await Task.sleep(for: .milliseconds(5))
        }
        try await Task.sleep(for: .milliseconds(400))
        enc.invalidate()
        let frames = box.all
        #expect(frames.count >= 28)
        let first = try #require(frames.first)
        #expect(first.isKeyframe)
        var parser = H264Parser()
        let sets = parser.feed(try #require(first.parameterSets)) + parser.flush()
        #expect(sets.map(\.type) == [7, 8])
        #expect(frames.dropFirst().allSatisfy { $0.parameterSets == nil })
        #expect(zip(frames, frames.dropFirst()).allSatisfy { $0.ptsMicros <= $1.ptsMicros })
        #expect(first.annexB.starts(with: [0, 0, 0, 1]))
    }

    @Test func keyframeOnRequest() async throws {
        let box = FrameBox()
        let enc = try VideoEncoder(width: 1920, height: 1080) { box.add($0) }
        for i in 0..<10 { enc.encode(testFrame(i * 40), ptsMicros: UInt64(i) * 16_667); try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(200))
        let before = box.all.count
        enc.requestKeyframe()
        for i in 10..<14 { enc.encode(testFrame(i * 40), ptsMicros: UInt64(i) * 16_667); try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(300))
        enc.invalidate()
        #expect(box.all.dropFirst(before).prefix(3).contains { $0.isKeyframe })
    }

    @Test func latencyPerFrame() async throws {
        let box = FrameBox()
        let enc = try VideoEncoder(width: 1920, height: 1080) { box.add($0) }
        var sent: [UInt64: Date] = [:]
        for i in 0..<30 {
            let pts = UInt64(i) * 16_667
            let frame = testFrame(i * 40)  // built before the clock starts
            sent[pts] = Date()
            enc.encode(frame, ptsMicros: pts)
            try await Task.sleep(for: .milliseconds(16))
        }
        try await Task.sleep(for: .milliseconds(300))
        enc.invalidate()
        let ms = box.stamped.compactMap { f, at in sent[f.ptsMicros].map { at.timeIntervalSince($0) * 1000 } }.sorted()
        let median = ms[ms.count / 2]
        print("encode latency median \(String(format: "%.1f", median)) ms over \(ms.count) frames")
        #expect(median < 20)
    }
}
