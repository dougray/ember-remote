import Foundation

/// How the watch reaches the iPhone app. Throws RelayError.phoneUnreachable
/// when the phone can't be reached or doesn't answer in `timeout` seconds.
public protocol BridgeTransport: Sendable {
    func send(_ message: [String: Any], timeout: Double) async throws -> [String: Any]
}

/// The watch's calls, answered by the iPhone app (see BridgeServer).
public struct PhoneCalls: RelayCalls {
    private let transport: BridgeTransport
    private let timeout: Double

    public init(transport: BridgeTransport, timeout: Double = 5) {
        self.transport = transport
        self.timeout = timeout
    }

    public func tvs() async throws -> [RelayTV] {
        try BridgeMessage.decodeTVs(try await call(BridgeMessage.tvsRequest()))
    }

    public func send(_ command: RelayCommand, tv: String, package: String?) async throws {
        if let e = BridgeMessage.decodeError(try await call(BridgeMessage.sendRequest(command, tv: tv, package: package))) {
            throw e
        }
    }

    private func call(_ message: [String: Any]) async throws -> [String: Any] {
        do {
            return try await transport.send(message, timeout: timeout)
        } catch let e as RelayError {
            throw e
        } catch {
            throw RelayError.phoneUnreachable
        }
    }
}

#if canImport(WatchConnectivity) && os(watchOS)
import WatchConnectivity

/// WatchConnectivity to the paired iPhone. A message wakes the iPhone app
/// in the background if it isn't running.
public final class WCTransport: NSObject, BridgeTransport, WCSessionDelegate, @unchecked Sendable {
    public override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Everything, including reading the session's state (which can stall
    /// while activation is pending), runs inside the timeout, so a stuck
    /// link always ends in phoneUnreachable.
    public func send(_ message: [String: Any], timeout: Double) async throws -> [String: Any] {
        let m = Reply(message)
        return try await withThrowingTaskGroup(of: Reply.self) { group in
            group.addTask {
                for _ in 0..<10 where WCSession.default.activationState != .activated {
                    try await Task.sleep(for: .milliseconds(100))
                }
                guard WCSession.default.activationState == .activated, WCSession.default.isReachable else {
                    throw RelayError.phoneUnreachable
                }
                return try await withCheckedThrowingContinuation { (c: CheckedContinuation<Reply, Error>) in
                    WCSession.default.sendMessage(m.value, replyHandler: { c.resume(returning: Reply($0)) },
                                                  errorHandler: { _ in c.resume(throwing: RelayError.phoneUnreachable) })
                }
            }
            group.addTask {
                try await Task.sleep(for: .seconds(timeout))
                throw RelayError.phoneUnreachable
            }
            let first = try await group.next()!
            group.cancelAll()
            return first.value
        }
    }

    private struct Reply: @unchecked Sendable {
        let value: [String: Any]
        init(_ v: [String: Any]) { value = v }
    }

    public func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
}
#endif
