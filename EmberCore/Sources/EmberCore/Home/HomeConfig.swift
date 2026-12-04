import Foundation

public struct HomeEntry: Codable, Hashable, Sendable {
    public var package: String
    public var label: String

    public init(package: String, label: String) {
        self.package = package
        self.label = label
    }
}

/// Another profile on the TV, for the Profiles row: its Android user id
/// (what Ember Link switches to) and the name the TV gives it.
public struct HomeProfile: Codable, Hashable, Sendable {
    public var id: Int
    public var name: String

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }
}

/// The rows Ember Home shows for one profile. Must match home/…/Config.java;
/// both are tested against Fixtures/home-config.json.
public struct HomeConfig: Codable, Equatable, Sendable {
    public var version = 1
    public var apps: [HomeEntry]
    public var games: [HomeEntry]
    /// Tile height as a fraction of the screen height (TV default 0.12).
    public var tileHeight: Double?
    /// "hdmi" shows only HDMI ports in the Inputs row.
    public var inputs: String?
    /// false hides the Settings and All apps tiles.
    public var extras: Bool?
    /// false makes the first TV app the same size as the rest.
    public var wideFirst: Bool?
    /// "red" (Ember Home's default) or "blue": this profile's colours.
    public var accent: String?
    /// The other profiles, for the Profiles row. Set by forProfile.
    public var profiles: [HomeProfile]?
    /// This profile is a kids profile: only its rows, no inputs or settings,
    /// and the PIN to leave. Off unless the owner turns it on. Always written
    /// when pushed; nil only in configs from before the switch existed.
    public var kids: Bool?

    public init(apps: [HomeEntry], games: [HomeEntry]) {
        self.apps = apps
        self.games = games
    }

    /// A config made today: a normal profile until the owner turns kids on.
    public static func newProfile(apps: [HomeEntry], games: [HomeEntry]) -> HomeConfig {
        var c = HomeConfig(apps: apps, games: games)
        c.kids = false
        return c
    }

    /// This profile's rows plus a Profiles row naming every other profile
    /// (none when it's the only one). Always says whether it's a kids
    /// profile; a config saved before the switch keeps the old rule (every
    /// profile but the main one).
    public func forProfile(_ user: TVUser, among users: [TVUser]) -> HomeConfig {
        var c = self
        c.kids = kids ?? (user.id != 0)
        let others = users.filter { $0.id != user.id }.map { HomeProfile(id: $0.id, name: $0.name) }
        c.profiles = others.isEmpty ? nil : others
        return c
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }
}
