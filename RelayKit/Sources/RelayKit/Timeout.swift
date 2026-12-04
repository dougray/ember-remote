import Foundation

/// Resumes a continuation exactly once, whichever caller gets there first.
private final class Once<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?

    init(_ c: CheckedContinuation<T, Error>) { continuation = c }

    func resume(_ result: Result<T, Error>) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(with: result)
    }
}

/// Waits for a callback-style answer, but never longer than `timeout`
/// seconds: then it throws `timeoutError`. A late answer is ignored. Unlike a
/// task group, this doesn't wait for work that ignores cancellation (such as
/// a WatchConnectivity message the phone never answers).
public func firstCallback<T: Sendable>(timeout: Double, timeoutError: Error = RelayError.phoneUnreachable,
                                       _ start: (@escaping @Sendable (Result<T, Error>) -> Void) -> Void) async throws -> T {
    try await withCheckedThrowingContinuation { (c: CheckedContinuation<T, Error>) in
        let once = Once(c)
        Task {
            try? await Task.sleep(for: .seconds(timeout))
            once.resume(.failure(timeoutError))
        }
        start { once.resume($0) }
    }
}

/// Polls `condition` until it's true or `timeout` seconds pass. True if it came true.
public func waitUntil(timeout: Double, every: Double = 0.05, _ condition: @Sendable () async -> Bool) async -> Bool {
    let end = ContinuousClock.now + .seconds(timeout)
    while ContinuousClock.now < end {
        if await condition() { return true }
        try? await Task.sleep(for: .seconds(every))
    }
    return await condition()
}
