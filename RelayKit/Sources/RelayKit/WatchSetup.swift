import Foundation

/// Relay setup sent from the iPhone to the watch over WatchConnectivity
/// (transferUserInfo), so the address and code are typed on the phone.
public enum WatchSetup: Equatable, Sendable {
    case useRelay(RelayCredentials)
    case stopUsingRelay

    public static func useRelay(_ c: RelayCredentials) -> [String: Any] {
        ["relay": (try? JSONEncoder().encode(c)) ?? Data()]
    }

    public static func stopUsingRelay() -> [String: Any] { ["relay": "off"] }

    public static func decode(_ message: [String: Any]) -> WatchSetup? {
        if let s = message["relay"] as? String, s == "off" { return .stopUsingRelay }
        guard let data = message["relay"] as? Data,
              let c = try? JSONDecoder().decode(RelayCredentials.self, from: data) else { return nil }
        return .useRelay(c)
    }

    /// What someone typed, as "address:port" (the relay's port if they left it off).
    public static func normalizedHost(_ typed: String) -> String {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.contains(":") ? t : "\(t):\(RelayDefaults.port)"
    }
}
