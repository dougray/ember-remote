import Foundation

public struct TVApp: Identifiable, Hashable, Codable, Sendable {
    /// The package name.
    public let id: String
    public let label: String

    public init(id: String, label: String) {
        self.id = id
        self.label = label
    }
}

public struct AppCatalog: Sendable {
    /// Fire TV's Settings, listed as an app; SafeLauncher opens it directly.
    public static let settingsPackage = "com.amazon.tv.settings.v2"

    /// System apps worth showing in the launcher, with friendly names.
    /// Fire OS 7 has no cheap way to read an app's label over adb, so other
    /// apps show their package name.
    public static let knownLabels: [String: String] = [
        "com.amazon.avod": "Prime Video",
        "com.amazon.firetv.youtube": "YouTube",
        "com.amazon.cloud9": "Silk Browser",
        "com.netflix.ninja": "Netflix",
        "com.plexapp.android": "Plex",
        "com.disney.disneyplus": "Disney+",
        "com.hulu.plus": "Hulu",
        "com.spotify.tv.android": "Spotify",
        "tv.twitch.android.viewer": "Twitch",
        "com.google.android.youtube.tv": "YouTube",
    ]

    let client: ADBClient
    let address: DeviceAddress

    public init(client: ADBClient, address: DeviceAddress) {
        self.client = client
        self.address = address
    }

    public func installedApps() async throws -> [TVApp] {
        let thirdParty = Self.packages(try await client.shell(address, "pm list packages -3"))
        let all = Set(Self.packages(try await client.shell(address, "pm list packages")))
        let curated = Self.knownLabels.keys.filter(all.contains)
        return Set(thirdParty + curated)
            .filter { !$0.contains(".overlay.") }  // resource overlays, not apps
            .filter { !$0.hasPrefix("org.embertv.") }  // Ember's own helpers on the TV
            .map { TVApp(id: $0, label: Self.knownLabels[$0] ?? $0) }
            .sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    /// "pkg/.Activity" for the app's TV launcher entry, or its phone-style
    /// launcher entry for sideloaded apps without one.
    public func launchComponent(for package: String) async throws -> String? {
        for category in ["LEANBACK_LAUNCHER", "LAUNCHER"] {
            let out = try await client.shell(address,
                "cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.\(category) \(package)")
            let last = out.split(whereSeparator: \.isNewline).last.map(String.init)?
                .trimmingCharacters(in: .whitespaces)
            if let last, last.hasPrefix(package + "/"), !last.contains(" ") { return last }
        }
        return nil
    }

    static func packages(_ listing: String) -> [String] {
        listing.split(whereSeparator: \.isNewline).compactMap { line in
            line.hasPrefix("package:") ? String(line.dropFirst("package:".count)).trimmingCharacters(in: .whitespaces) : nil
        }
    }
}
