import Foundation

/// Where the Mac finds Ember Relay: host and certificate fingerprint in
/// UserDefaults, the admin token in the Keychain.
public struct AdminSettings: Sendable {
    private nonisolated(unsafe) let defaults: UserDefaults
    private let token: KeychainItem

    public init(defaults: UserDefaults = .standard, keychainService: String = "org.embertv.relay.admin") {
        self.defaults = defaults
        self.token = KeychainItem(service: keychainService, account: "admin-token")
    }

    public var host: String {
        get { defaults.string(forKey: "relay.host") ?? RelayDefaults.host }
        set { defaults.set(newValue, forKey: "relay.host") }
    }

    public var fingerprint: String? {
        get { defaults.string(forKey: "relay.fingerprint") }
        set { defaults.set(newValue, forKey: "relay.fingerprint") }
    }

    public func adminToken() -> String? {
        token.read().flatMap { String(data: $0, encoding: .utf8) }
    }

    public func setAdminToken(_ value: String?) throws {
        try token.write(value.map { Data($0.utf8) })
    }

    public var isReady: Bool { fingerprint != nil && adminToken() != nil }

    /// A client for the admin API, once connected.
    public func admin() -> RelayAdmin? {
        guard let fingerprint, let t = adminToken() else { return nil }
        return RelayAdmin(host: host, adminToken: t, fingerprint: fingerprint)
    }

    /// Reads the relay's setup.txt ("admin-token=..." and "fingerprint=..." lines).
    public static func parseSetup(_ text: String) -> (token: String, fingerprint: String)? {
        var token: String?, fp: String?
        for line in text.split(whereSeparator: \.isNewline) {
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("admin-token=") { token = String(l.dropFirst("admin-token=".count)) }
            if l.hasPrefix("fingerprint=") { fp = String(l.dropFirst("fingerprint=".count)).lowercased() }
        }
        guard let token, !token.isEmpty, token.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }),
              let fp, fp.count == 64, fp.allSatisfy({ "0123456789abcdef".contains($0) }) else { return nil }
        return (token, fp)
    }
}
