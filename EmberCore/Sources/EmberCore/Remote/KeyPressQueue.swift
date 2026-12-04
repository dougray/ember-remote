import Foundation

/// Sends remote presses one at a time, in order.
///
/// Separate taps are never dropped: moving around a PIN pad, a lost tap
/// means the wrong digit. Automatic key-repeat from a held Mac key (10–30
/// a second) is different: repeats are dropped while a press is still
/// going out, so a held arrow stops promptly when let go. The tap backlog
/// is capped, and an error drops it, so nothing is delivered long after
/// the user stopped watching.
public final class KeyPressQueue: @unchecked Sendable {
    public typealias Press = @Sendable (RemoteKey) async throws -> Void

    private let lock = NSLock()
    private var inFlight = false
    public static let maxPending = 8
    private var pending: [RemoteKey] = []
    private let press: Press
    private let onError: @Sendable (Error) -> Void

    public init(onError: @escaping @Sendable (Error) -> Void = { _ in }, press: @escaping Press) {
        self.press = press
        self.onError = onError
    }

    /// True when nothing is being sent or waiting.
    public var isIdle: Bool { lock.withLock { !inFlight } }

    public func submit(_ key: RemoteKey, isRepeat: Bool = false) {
        let start: Bool = lock.withLock {
            if inFlight {
                if !isRepeat, pending.count < Self.maxPending { pending.append(key) }
                return false
            }
            inFlight = true
            return true
        }
        if start { Task { await self.drain(first: key) } }
    }

    private func drain(first: RemoteKey) async {
        var key: RemoteKey? = first
        while let k = key {
            do {
                try await press(k)
            } catch {
                lock.withLock { pending = [] }
                onError(error)
            }
            key = lock.withLock {
                guard !pending.isEmpty else {
                    inFlight = false
                    return nil
                }
                return pending.removeFirst()
            }
        }
    }
}
