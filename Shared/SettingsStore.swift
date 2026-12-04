import Foundation
import EmberCore

struct SavedDevice: Codable, Hashable, Identifiable {
    let id: UUID
    var name: String
    var address: DeviceAddress
}

/// Everything Ember remembers between launches, in UserDefaults.
@MainActor
final class SettingsStore {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var devices: [SavedDevice] {
        get { decode([SavedDevice].self, "devices") ?? [] }
        set { encode(newValue, "devices") }
    }

    var currentDeviceID: UUID? {
        get { defaults.string(forKey: "currentDeviceID").flatMap(UUID.init) }
        set { defaults.set(newValue?.uuidString, forKey: "currentDeviceID") }
    }

    var mediaKeysEnabled: Bool {
        get { defaults.object(forKey: "mediaKeysEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "mediaKeysEnabled") }
    }

    var captureFolder: URL {
        get {
            #if os(macOS)
            defaults.url(forKey: "captureFolder")
                ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Movies/Ember")
            #else
            // iPhone captures go to Photos; this is only the staging folder.
            defaults.url(forKey: "captureFolder")
                ?? FileManager.default.temporaryDirectory.appending(path: "Ember")
            #endif
        }
        set { defaults.set(newValue, forKey: "captureFolder") }
    }

    var pinnedApps: [String] {
        get { defaults.stringArray(forKey: "pinnedApps") ?? [] }
        set { defaults.set(newValue, forKey: "pinnedApps") }
    }

    var secondScreenOptions: SessionOptions {
        get {
            var o = SessionOptions()
            if let m = defaults.string(forKey: "screenMode").flatMap(ScreenMode.init) { o.mode = m }
            if defaults.integer(forKey: "screenWidth") >= 3840 { (o.width, o.height) = (3840, 2160) }
            if let a = defaults.string(forKey: "audioRoute").flatMap(AudioRoute.init) { o.audio = a }
            return o
        }
        set {
            defaults.set(newValue.mode.rawValue, forKey: "screenMode")
            defaults.set(newValue.width, forKey: "screenWidth")
            defaults.set(newValue.audio.rawValue, forKey: "audioRoute")
        }
    }

    /// Ember's virtual display keeps one identity per Mac so macOS remembers
    /// "Set as Default" in its "What do you want to show?" prompt.
    var displaySerial: UInt32 {
        if let s = defaults.object(forKey: "displaySerial") as? Int, s > 0 { return UInt32(s) }
        let s = UInt32.random(in: 1...0xFF_FFFF)
        defaults.set(Int(s), forKey: "displaySerial")
        return s
    }

    /// Ember Home's rows, per TV profile id. Personal; stays on this Mac.
    var homeConfigs: [Int: HomeConfig] {
        get { decode([Int: HomeConfig].self, "homeConfigs") ?? [:] }
        set { encode(newValue, "homeConfigs") }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private func encode<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
