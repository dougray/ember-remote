import Foundation

public struct TVUser: Equatable, Sendable {
    public let id: Int
    public let name: String

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }
}

public enum TakeoverStatus: Equatable, Sendable {
    case notInstalled, off, on
}

public enum HomeSetupError: Error, Equatable, Sendable {
    /// Fire OS makes Ember Home's folder in a profile only once Ember Home
    /// has run there.
    case profileNotOpened(name: String)
    case badPin

    public var userMessage: String {
        switch self {
        case .badPin:
            "Use 4 to 8 digits for the PIN."
        case .profileNotOpened(let name):
            "Switch the TV to \(name) once, so Ember Home can set itself up there. Then come back and try again."
        }
    }
}

/// Installs Ember Home on every profile, switches its Home takeover (an
/// accessibility service) on and off without disturbing other services,
/// and sends each profile its rows.
public struct HomeInstaller: Sendable {
    public static let package = "org.embertv.home"
    public static let service = "org.embertv.home/org.embertv.home.HomeGuardService"

    let client: ADBClient
    let address: DeviceAddress

    public init(client: ADBClient, address: DeviceAddress) {
        self.client = client
        self.address = address
    }

    public func users() async throws -> [TVUser] {
        let out = try await client.shell(address, "pm list users")
        let pattern = /UserInfo\{(\d+):([^:}]*):/
        return out.matches(of: pattern).compactMap { m in Int(m.1).map { TVUser(id: $0, name: String(m.2)) } }
    }

    public func install(apk: URL, users: [TVUser]) async throws {
        // Updating an app makes Fire OS drop its accessibility service, so
        // note where the takeover was on and turn it back on afterwards.
        var wasOn: [TVUser] = []
        for u in users where ((try? await services(u)) ?? []).contains(Self.service) { wasOn.append(u) }
        try await client.install(address, apk: apk)
        for u in users where u.id != 0 {
            _ = try await client.shell(address, "pm install-existing --user \(u.id) \(Self.package)")
        }
        // Lets Ember Home put its own takeover back after a force stop
        // (TakeoverRepair on the TV). Optional: a refusal costs only that.
        for u in users {
            _ = try? await client.shell(address, "pm grant --user \(u.id) \(Self.package) android.permission.WRITE_SECURE_SETTINGS")
        }
        for u in wasOn { try await rebindTakeover(user: u) }
    }

    /// Off and on again in the setting, which makes Fire OS bind the service afresh.
    func rebindTakeover(user: TVUser) async throws {
        let list = try await services(user)
        try await setServices(list.filter { $0 != Self.service }, user: user)
        try await setServices(list.contains(Self.service) ? list : list + [Self.service], user: user)
        _ = try await client.shell(address, "settings --user \(user.id) put secure accessibility_enabled 1")
    }

    public func status(user: TVUser) async throws -> TakeoverStatus {
        let pkgs = try await client.shell(address, "pm list packages --user \(user.id) \(Self.package)")
        guard pkgs.split(whereSeparator: \.isNewline).contains(where: { $0.trimmingCharacters(in: .whitespaces) == "package:\(Self.package)" }) else {
            return .notInstalled
        }
        guard try await services(user).contains(Self.service) else { return .off }
        // Turned on in settings isn't the same as running: Fire OS can leave
        // a crashed or unbound service listed. Check the live state for this
        // profile when the TV reports it (a profile that isn't active has no
        // live state; then the setting is all there is).
        let dump = try await client.shell(address, "dumpsys accessibility")
        if let bound = Self.boundServices(dump, user: user.id), !bound.contains("label=\(Self.label)") { return .off }
        return .on
    }

    static let label = "Ember Home"

    /// The "Bound services" line of this profile's section, if present.
    static func boundServices(_ dump: String, user: Int) -> String? {
        var inSection = false
        for line in dump.split(whereSeparator: \.isNewline).map(String.init) {
            if line.contains("User state[attributes:{id=") {
                inSection = line.contains("User state[attributes:{id=\(user),")
            } else if inSection, line.trimmingCharacters(in: .whitespaces).hasPrefix("Bound services:") {
                return line
            }
        }
        return nil
    }

    /// Sends the rows first, then turns the takeover on, so a profile is
    /// never taken over without its rows (a kids profile without rows would
    /// otherwise have nothing locking it down on the Mac side).
    public func turnOn(user: TVUser, config: HomeConfig) async throws {
        try await push(config, user: user)
        try await enableTakeover(user: user)
    }

    public func enableTakeover(user: TVUser) async throws {
        var list = try await services(user)
        if !list.contains(Self.service) {
            list.append(Self.service)
            try await setServices(list, user: user)
        }
        _ = try await client.shell(address, "settings --user \(user.id) put secure accessibility_enabled 1")
    }

    public func disableTakeover(user: TVUser) async throws {
        var list = try await services(user)
        guard list.contains(Self.service) else { return }
        list.removeAll { $0 == Self.service }
        try await setServices(list, user: user)
        if list.isEmpty {
            _ = try await client.shell(address, "settings --user \(user.id) put secure accessibility_enabled 0")
        }
    }

    /// Written to the profile's own storage, where Ember Home reads it. Sent
    /// as base64 so labels with quotes or symbols can't break the command,
    /// and written to a temporary file then moved into place, so Ember Home
    /// never reads half a file.
    public func push(_ config: HomeConfig, user: TVUser) async throws {
        let dir = "/storage/emulated/\(user.id)/Android/data/\(Self.package)/files"
        let b64 = try config.encoded().base64EncodedString()
        do {
            _ = try await client.shell(address,
                "mkdir -p \(dir) && echo \(b64) | base64 -d > \(dir)/home.json.tmp && mv -f \(dir)/home.json.tmp \(dir)/home.json")
        } catch ADBError.failed(let detail) where detail.contains("Permission denied") {
            throw HomeSetupError.profileNotOpened(name: user.name)
        }
    }

    /// The PIN Ember Home asks on a kids screen before switching profiles.
    /// Sent straight to Ember Home in that profile, which keeps only a hash;
    /// it's never written to a file.
    public func setProfilePin(_ pin: String, user: TVUser) async throws {
        guard pin.wholeMatch(of: /[0-9]{4,8}/) != nil else { throw HomeSetupError.badPin }
        let out = try await client.shell(address,
            "am broadcast --user \(user.id) --include-stopped-packages -a org.embertv.home.SET_PIN -n \(Self.package)/.PinReceiver --es pin \(pin)")
        guard out.contains("data=\"pin set\"") else { throw HomeSetupError.profileNotOpened(name: user.name) }
    }

    private func services(_ user: TVUser) async throws -> [String] {
        let raw = try await client.shell(address, "settings --user \(user.id) get secure enabled_accessibility_services")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, raw != "null" else { return [] }
        return raw.split(separator: ":").map(String.init)
    }

    private func setServices(_ list: [String], user: TVUser) async throws {
        if list.isEmpty {
            _ = try await client.shell(address, "settings --user \(user.id) delete secure enabled_accessibility_services")
        } else {
            _ = try await client.shell(address, "settings --user \(user.id) put secure enabled_accessibility_services '\(list.joined(separator: ":"))'")
        }
    }
}
