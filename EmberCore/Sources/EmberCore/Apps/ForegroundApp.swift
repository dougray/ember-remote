import Foundation

public struct ForegroundActivity: Equatable, Sendable {
    public let package: String
    public let activity: String

    public init(package: String, activity: String) {
        self.package = package
        self.activity = activity
    }
}

/// Reads which app is in front on the TV. This is the check that keeps
/// automation from typing into a parental-controls PIN prompt.
public enum ForegroundApp {
    /// Trimmed with grep so the 5 s shell timeout isn't spent on transfer;
    /// `; true` keeps a no-match from looking like a failure. The focused
    /// window is read too: a prompt drawn as a window over an app (rather
    /// than as its own activity) still has to count as "something else".
    static let command = "dumpsys activity activities | grep -E 'mResumedActivity|ResumedActivity'; dumpsys window | grep mCurrentFocus; true"

    /// Home screens Ember never force-stops.
    static let homePackages: Set<String> = ["com.amazon.tv.launcher"]

    public static func parse(_ dumpsys: String) -> ForegroundActivity? {
        let resumed = /(?:mResumedActivity|ResumedActivity):\s*ActivityRecord\{\S+ u\d+ ([^\/\s]+)\/([^\s}]+)/
        let focus = /mCurrentFocus=Window\{\S+ u\d+ ([^\/\s}]+)\/([^\s}]+)/
        guard let m = dumpsys.firstMatch(of: resumed) else { return nil }
        if let f = dumpsys.firstMatch(of: focus), f.1 != m.1 {
            return ForegroundActivity(package: String(f.1), activity: String(f.2))
        }
        return ForegroundActivity(package: String(m.1), activity: String(m.2))
    }

    public static func current(client: ADBClient, address: DeviceAddress) async throws -> ForegroundActivity? {
        parse(try await client.shell(address, command))
    }
}
