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

    public func art(package: String) async -> Data? {
        BridgeMessage.decodeArt((try? await call(BridgeMessage.artRequest(package))) ?? [:])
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
    private let setupLock = NSLock()
    private var setupHandler: (@Sendable (WatchSetup) -> Void)?
    private var pendingSetup: WatchSetup?

    /// Relay setup sent from the iPhone (see WatchSetup). Setup that arrived
    /// before anyone was listening (the app launched to receive it) is
    /// handed over as soon as a handler is set.
    public var onSetup: (@Sendable (WatchSetup) -> Void)? {
        get { setupLock.withLock { setupHandler } }
        set {
            let pending: WatchSetup? = setupLock.withLock {
                setupHandler = newValue
                defer { pendingSetup = nil }
                return newValue == nil ? nil : pendingSetup
            }
            if let pending, let newValue { newValue(pending) }
        }
    }

    public override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Everything, including reading the session's state (which can stall
    /// while activation is pending), runs inside the timeout, and a message
    /// the phone never answers can't hold the watch past it.
    public func send(_ message: [String: Any], timeout: Double) async throws -> [String: Any] {
        let m = Reply(message)
        let reply: Reply = try await firstCallback(timeout: timeout) { done in
            Task {
                for _ in 0..<10 where WCSession.default.activationState != .activated {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                guard WCSession.default.activationState == .activated, WCSession.default.isReachable else {
                    done(.failure(RelayError.phoneUnreachable))
                    return
                }
                WCSession.default.sendMessage(m.value, replyHandler: { done(.success(Reply($0))) },
                                              errorHandler: { _ in done(.failure(RelayError.phoneUnreachable)) })
            }
        }
        return reply.value
    }

    private struct Reply: @unchecked Sendable {
        let value: [String: Any]
        init(_ v: [String: Any]) { value = v }
    }

    public func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}

    public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let setup = WatchSetup.decode(userInfo) else { return }
        let handler: (@Sendable (WatchSetup) -> Void)? = setupLock.withLock {
            if setupHandler == nil { pendingSetup = setup }
            return setupHandler
        }
        handler?(setup)
    }
}
#endif
