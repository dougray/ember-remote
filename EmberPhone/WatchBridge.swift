import Foundation
import RelayKit
import WatchConnectivity

/// Answers the Apple Watch: each message goes to BridgeServer, which uses
/// this phone's own connection to the TV.
final class WatchBridge: NSObject, WCSessionDelegate, @unchecked Sendable {
    private let server: BridgeServer

    @MainActor
    init(model: AppModel) {
        server = BridgeServer(
            tvs: { await model.bridgeTVs() },
            send: { command, _, package in try await model.bridgeSend(command, package: package) },
            art: { package in await model.bridgeArt(package) })
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        nonisolated(unsafe) let message = message
        nonisolated(unsafe) let reply = replyHandler
        Task {
            reply(await server.handle(message))
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
}
