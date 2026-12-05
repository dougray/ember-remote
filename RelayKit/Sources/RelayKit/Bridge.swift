import Foundation

/// The watch ↔ iPhone messages, as WatchConnectivity dictionaries.
/// Requests carry "op" ("tvs" or "send"); a send also carries "command",
/// "tv" and, for open_app, "package". Replies carry "tvs" (JSON data of
/// [RelayTV]) or "error" plus "message".
public enum BridgeMessage {
    public static func tvsRequest() -> [String: Any] { ["op": "tvs"] }

    public static func artRequest(_ package: String) -> [String: Any] { ["op": "art", "package": package] }

    /// The tile picture for an app, or nil when the phone has none.
    public static func decodeArt(_ reply: [String: Any]) -> Data? { reply["art"] as? Data }

    public static func sendRequest(_ c: RelayCommand, tv: String, package: String?) -> [String: Any] {
        var m: [String: Any] = ["op": "send", "command": c.rawValue, "tv": tv]
        if let package { m["package"] = package }
        return m
    }

    public static func decodeTVs(_ reply: [String: Any]) throws -> [RelayTV] {
        if let e = decodeError(reply) { throw e }
        guard let data = reply["tvs"] as? Data, let tvs = try? JSONDecoder().decode([RelayTV].self, from: data) else {
            throw RelayError.phoneUnreachable
        }
        return tvs
    }

    /// The error a reply carries, or nil for success.
    public static func decodeError(_ reply: [String: Any]) -> RelayError? {
        guard let kind = reply["error"] as? String else { return nil }
        let message = reply["message"] as? String
        switch kind {
        case "tvUnreachable": return .tvUnreachable(message ?? RelayError.phoneUnreachable.message)
        case "forbidden": return .forbidden
        case "noTV": return .noTV
        default: return .phoneUnreachable
        }
    }

    static func error(_ kind: String, _ message: String? = nil) -> [String: Any] {
        var m: [String: Any] = ["error": kind]
        if let message { m["message"] = message }
        return m
    }

    static func ok() -> [String: Any] { ["ok": true] }
}

/// A send's result, Sendable so it can cross from the queued task.
enum BridgeOutcome: Sendable {
    case ok
    case error(String, String?)

    var reply: [String: Any] {
        switch self {
        case .ok: BridgeMessage.ok()
        case .error(let kind, let message): BridgeMessage.error(kind, message)
        }
    }
}

/// The iPhone's side: answers the watch using the phone's own TV connection.
/// Sends run one at a time. A send still waiting after `waitMs` is dropped,
/// never sent late; one still running after `runMs` is answered "Can't
/// reach" so the watch hears back before its own 5 s timeout
/// (waitMs + runMs stays under it).
public actor BridgeServer {
    nonisolated private let tvs: @Sendable () async -> [RelayTV]
    nonisolated private let art: @Sendable (String) async -> Data?
    private let send: @Sendable (RelayCommand, String, String?) async throws -> Void
    private let waitMs: Int
    private let runMs: Int
    private var tail: Task<Void, Never>?

    public init(tvs: @escaping @Sendable () async -> [RelayTV],
                send: @escaping @Sendable (RelayCommand, String, String?) async throws -> Void,
                art: @escaping @Sendable (String) async -> Data? = { _ in nil },
                waitMs: Int = 1500, runMs: Int = 3000) {
        self.tvs = tvs
        self.art = art
        self.send = send
        self.waitMs = waitMs
        self.runMs = runMs
    }

    /// Nonisolated so the dictionaries never cross into the actor: the
    /// message is read here, and only Sendable values go inside.
    public nonisolated func handle(_ message: [String: Any]) async -> [String: Any] {
        switch message["op"] as? String {
        case "tvs":
            guard let data = try? JSONEncoder().encode(await tvs()) else { return BridgeMessage.error("phone") }
            return ["tvs": data]
        case "art":
            guard let package = message["package"] as? String, let data = await art(package) else { return [:] }
            return ["art": data]
        case "send":
            guard let raw = message["command"] as? String, let command = RelayCommand(rawValue: raw),
                  let tvId = message["tv"] as? String else { return BridgeMessage.error("bad") }
            let package = message["package"] as? String
            guard let tv = await tvs().first(where: { $0.id == tvId }) else { return BridgeMessage.error("noTV") }
            if command == .openApp && !tv.apps.contains(where: { $0.package == package }) {
                return BridgeMessage.error("forbidden")
            }
            return await runInTurn(command, tv: tv, package: package).reply
        default:
            return BridgeMessage.error("bad")
        }
    }

    private func runInTurn(_ command: RelayCommand, tv: RelayTV, package: String?) async -> BridgeOutcome {
        let deadline = ContinuousClock.now + .milliseconds(waitMs)
        let unreachable = BridgeOutcome.error("tvUnreachable", "Can't reach \(tv.name). Is it on?")
        let previous = tail
        let send = self.send
        let runMs = self.runMs
        let tvId = tv.id
        let job = Task<BridgeOutcome, Never> {
            await previous?.value
            guard ContinuousClock.now < deadline else { return unreachable }
            do {
                return try await firstCallback(timeout: Double(runMs) / 1000) { (done: @escaping @Sendable (Result<BridgeOutcome, Error>) -> Void) in
                    Task {
                        do {
                            try await send(command, tvId, package)
                            done(.success(.ok))
                        } catch let e as RelayError {
                            if case .tvUnreachable(let line) = e { done(.success(.error("tvUnreachable", line))) }
                            else { done(.success(.error("phone", e.message))) }
                        } catch {
                            done(.success(unreachable))
                        }
                    }
                }
            } catch {
                return unreachable   // still running after runMs
            }
        }
        tail = Task { _ = await job.value }
        return await job.value
    }
}
