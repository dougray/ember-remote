import CoreGraphics
import CoreVideo
import Foundation
import Testing
@testable import EmberCore

final class CountBox: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    private var size = (0, 0)
    func add(_ pb: CVPixelBuffer) { lock.withLock { n += 1; size = (CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb)) } }
    var count: Int { lock.withLock { n } }
    var lastSize: (Int, Int) { lock.withLock { size } }
}

/// Needs the Screen Recording permission for the test runner. Frames are
/// counted, never saved.  EMBER_CAPTURE_TESTS=1 swift test --filter ScreenCapturer
@Suite(.enabled(if: ProcessInfo.processInfo.environment["EMBER_CAPTURE_TESTS"] != nil))
struct ScreenCapturerTests {
    @Test func capturesMainDisplayAtRequestedSize() async throws {
        let box = CountBox()
        let cap = try await ScreenCapturer(source: .display(CGMainDisplayID()), width: 1920, height: 1080, fps: 30) { pb, _ in box.add(pb) }
        try await Task.sleep(for: .seconds(1.5))
        await cap.stop()
        print("captured \(box.count) frames, last \(box.lastSize)")
        #expect(box.count >= 1)
        #expect(box.lastSize == (1920, 1080))
    }
}
