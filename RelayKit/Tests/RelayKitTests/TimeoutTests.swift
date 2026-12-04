import Foundation
import Testing
@testable import RelayKit

/// The watch must never wait on a callback that may not come.
struct TimeoutTests {
    @Test func firstAnswerWins() async throws {
        let v: Int = try await firstCallback(timeout: 1) { done in done(.success(7)) }
        #expect(v == 7)
    }

    /// A callback that never comes (WatchConnectivity sitting on a message) still ends on time.
    @Test func neverAnsweringTimesOut() async {
        let start = ContinuousClock.now
        await #expect(throws: RelayError.phoneUnreachable) {
            let _: Int = try await firstCallback(timeout: 0.3) { _ in }
        }
        #expect(ContinuousClock.now - start < .seconds(1))
    }

    /// An answer after the timeout is ignored, never a second resume.
    @Test func lateAnswerIsIgnored() async {
        await #expect(throws: RelayError.phoneUnreachable) {
            let _: Int = try await firstCallback(timeout: 0.1) { done in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { done(.success(1)) }
            }
        }
        try? await Task.sleep(for: .milliseconds(400))
    }

    @Test func waitUntilSeesCondition() async {
        let flag = Flag()
        Task { try? await Task.sleep(for: .milliseconds(100)); await flag.set() }
        #expect(await waitUntil(timeout: 1) { await flag.value })
    }

    @Test func waitUntilGivesUp() async {
        let start = ContinuousClock.now
        #expect(await waitUntil(timeout: 0.2) { false } == false)
        #expect(ContinuousClock.now - start < .seconds(1))
    }
}

actor Flag {
    var value = false
    func set() { value = true }
}
