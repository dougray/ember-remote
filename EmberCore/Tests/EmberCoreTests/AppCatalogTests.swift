import Testing
@testable import EmberCore

@Suite struct AppCatalogTests {
    let tv = DeviceAddress(host: "192.0.2.10")
    func shell(_ c: String) -> [String] { ["-s", "192.0.2.10:5555", "shell", c] }
    func resolve(_ cat: String, _ pkg: String) -> [String] {
        shell("cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.\(cat) \(pkg)")
    }

    @Test func listsThirdPartyPlusInstalledCuratedApps() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("pm list packages -3"), "package:com.plexapp.android\npackage:org.example.game\n")
        fake.always(shell("pm list packages"),
                    "package:com.plexapp.android\npackage:org.example.game\npackage:com.amazon.avod\npackage:com.amazon.tv.settings\n")
        let apps = try await AppCatalog(client: ADBClient(runner: fake), address: tv).installedApps()
        #expect(apps.map(\.id) == ["org.example.game", "com.plexapp.android", "com.amazon.avod"])
        #expect(apps.map(\.label) == ["org.example.game", "Plex", "Prime Video"])
    }

    /// Settings is the remote's gear button, not an app tile.
    @Test func leavesOutTVSettings() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("pm list packages -3"), "package:com.plexapp.android\n")
        fake.always(shell("pm list packages"), "package:com.plexapp.android\npackage:com.amazon.tv.settings.v2\n")
        let apps = try await AppCatalog(client: ADBClient(runner: fake), address: tv).installedApps()
        #expect(apps.map(\.id) == ["com.plexapp.android"])
    }

    /// Ember's own helpers on the TV aren't apps to open or put on the home screen.
    @Test func leavesOutEmbersOwnApps() async throws {
        let fake = FakeADBRunner()
        let listing = "package:com.plexapp.android\npackage:org.embertv.home\npackage:org.embertv.link\npackage:org.embertv.receiver\n"
        fake.always(shell("pm list packages -3"), listing)
        fake.always(shell("pm list packages"), listing)
        let apps = try await AppCatalog(client: ADBClient(runner: fake), address: tv).installedApps()
        #expect(apps.map(\.id) == ["com.plexapp.android"])
    }

    @Test func hidesResourceOverlays() async throws {
        let fake = FakeADBRunner()
        let listing = "package:com.plexapp.android\npackage:com.amazon.tv.legal.notices.overlay.localisation.common\n"
        fake.always(shell("pm list packages -3"), listing)
        fake.always(shell("pm list packages"), listing)
        let apps = try await AppCatalog(client: ADBClient(runner: fake), address: tv).installedApps()
        #expect(apps.map(\.id) == ["com.plexapp.android"])
    }

    @Test func resolvesLeanbackActivity() async throws {
        let fake = FakeADBRunner()
        fake.always(resolve("LEANBACK_LAUNCHER", "com.plexapp.android"),
                    "priority=0 preferredOrder=0 match=0x108000 specificIndex=-1 isDefault=false\ncom.plexapp.android/com.plexapp.plex.activities.SplashActivity\n")
        let c = try await AppCatalog(client: ADBClient(runner: fake), address: tv).launchComponent(for: "com.plexapp.android")
        #expect(c == "com.plexapp.android/com.plexapp.plex.activities.SplashActivity")
    }

    @Test func fallsBackToLauncherCategory() async throws {
        let fake = FakeADBRunner()
        fake.always(resolve("LEANBACK_LAUNCHER", "org.example.app"), "No activity found\n")
        fake.always(resolve("LAUNCHER", "org.example.app"), "priority=0\norg.example.app/.Main\n")
        #expect(try await AppCatalog(client: ADBClient(runner: fake), address: tv).launchComponent(for: "org.example.app") == "org.example.app/.Main")
    }

    @Test func nilWhenNotLaunchable() async throws {
        let fake = FakeADBRunner()
        fake.always(resolve("LEANBACK_LAUNCHER", "org.example.svc"), "No activity found\n")
        fake.always(resolve("LAUNCHER", "org.example.svc"), "No activity found\n")
        #expect(try await AppCatalog(client: ADBClient(runner: fake), address: tv).launchComponent(for: "org.example.svc") == nil)
    }
}
