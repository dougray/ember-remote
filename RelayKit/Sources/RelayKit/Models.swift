import Foundation

/// A TV a watch may control, as the relay describes it.
public struct RelayTV: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var accent: String
    public var reachable: Bool
    public var apps: [RelayApp]

    public init(id: String, name: String, accent: String, reachable: Bool, apps: [RelayApp]) {
        self.id = id
        self.name = name
        self.accent = accent
        self.reachable = reachable
        self.apps = apps
    }
}

/// One tile from the TV's Ember Home.
public struct RelayApp: Codable, Hashable, Sendable {
    public var label: String
    public var package: String

    public init(label: String, package: String) {
        self.label = label
        self.package = package
    }
}

/// What a watch can ask a TV to do. Raw values are the relay's wire names.
public enum RelayCommand: String, Codable, Sendable, CaseIterable {
    case playPause = "play_pause", volumeUp = "volume_up", volumeDown = "volume_down"
    case up, down, left, right, ok, back, home, power
    case openApp = "open_app"
}

/// What a paired watch keeps (in its Keychain).
public struct RelayCredentials: Codable, Hashable, Sendable {
    public var host: String          // "address:port"
    public var token: String
    public var fingerprint: String   // lowercase hex SHA-256 of the relay's certificate

    public init(host: String, token: String, fingerprint: String) {
        self.host = host
        self.token = token
        self.fingerprint = fingerprint
    }
}

/// A TV as the Mac's admin screen sees it (with its address).
public struct RelayAdminTV: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var address: String
    public var accent: String
    public var reachable: Bool
}

/// A paired watch, for the Mac's list.
public struct RelayWatch: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var tvIds: [String]
    public var pairedAt: Int64   // ms since 1970

    public var pairedDate: Date { Date(timeIntervalSince1970: Double(pairedAt) / 1000) }
}

public enum RelayDefaults {
    public static let port = 47810
    public static let host = "ember-relay.home.arpa:47810"
}
