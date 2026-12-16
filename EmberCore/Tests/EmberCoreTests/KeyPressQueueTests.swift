import Foundation
import Testing
@testable import EmberCore

/// Records presses; each takes `delay` and can be told to fail.
actor PressRecorder {
    var pressed: [RemoteKey] = []
    var failNext = false
    func press(_ k: RemoteKey, delay: Double) async throws {
        try await Task.sleep(for: .seconds(delay))
        if failNext { failNext = false; throw ADBError.timedOut(seconds: 5) }
        pressed.append(k)
    }
    func setFailNext() { failNext = true }
}

@Suite struct KeyPressQueueTests {
    @Test func heldKeyDoesNotPileUp() async throws {
        let rec = PressRecorder()
        let q = KeyPressQueue { k in try await rec.press(k, delay: 0.05) }
        q.submit(.down)
        for _ in 0..<30 { q.submit(.down, isRepeat: true) }  // key-repeat burst while the first press is in flight
        await eventually { await !rec.pressed.isEmpty }
        try await Task.sleep(for: .milliseconds(400))   // time for any extra presses to show
        let n = await rec.pressed.count
        #expect(n <= 2)
        #expect(n >= 1)
    }

    /// Fast separate taps (moving around a PIN pad) must all arrive, in order.
    @Test func fastTapsAreNeverDropped() async throws {
        let rec = PressRecorder()
        let q = KeyPressQueue { k in try await rec.press(k, delay: 0.03) }
        let taps: [RemoteKey] = [.down, .down, .right, .select, .up, .left, .select]
        for k in taps { q.submit(k) }
        await eventually { await rec.pressed.count >= taps.count }
        #expect(await rec.pressed == taps)
    }

    @Test func repeatsAreDroppedButTapsKept() async throws {
        let rec = PressRecorder()
        let q = KeyPressQueue { k in try await rec.press(k, delay: 0.05) }
        q.submit(.right)
        for _ in 0..<10 { q.submit(.right, isRepeat: true) }
        q.submit(.select)
        await eventually { await rec.pressed.last == .select }
        let pressed = await rec.pressed
        #expect(pressed.first == .right)
        #expect(pressed.last == .select)
        #expect(pressed.count <= 3)
    }

    @Test func tapBacklogIsBounded() async throws {
        let rec = PressRecorder()
        let q = KeyPressQueue { k in try await rec.press(k, delay: 0.02) }
        for _ in 0..<50 { q.submit(.down) }
        try await Task.sleep(for: .milliseconds(600))
        #expect(await rec.pressed.count <= KeyPressQueue.maxPending + 1)
    }

    @Test func errorClearsPendingAndReports() async throws {
        let rec = PressRecorder()
        await rec.setFailNext()
        let errors = ErrorBox()
        let q = KeyPressQueue(onError: { e in errors.add(e) }) { k in try await rec.press(k, delay: 0.05) }
        q.submit(.down); q.submit(.select)
        await eventually { errors.count > 0 }
        try await Task.sleep(for: .milliseconds(100))   // time for a dropped press to show
        #expect(await rec.pressed.isEmpty)
        #expect(errors.count == 1)
    }

    @Test func separateTapsAllArrive() async throws {
        let rec = PressRecorder()
        let q = KeyPressQueue { k in try await rec.press(k, delay: 0.01) }
        for k in [RemoteKey.up, .down, .left] {
            q.submit(k)
            try await Task.sleep(for: .milliseconds(60))
        }
        await eventually { await rec.pressed.count >= 3 }
        #expect(await rec.pressed == [.up, .down, .left])
    }
}

final class ErrorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var errors: [Error] = []
    func add(_ e: Error) { lock.withLock { errors.append(e) } }
    var count: Int { lock.withLock { errors.count } }
}
