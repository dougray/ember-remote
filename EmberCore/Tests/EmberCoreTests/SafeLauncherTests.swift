import Testing
@testable import EmberCore

@Suite struct SafeLauncherTests {
    let tv = DeviceAddress(host: "192.0.2.10")
    let plex = "com.plexapp.android"
    let component = "com.plexapp.android/com.plexapp.plex.activities.SplashActivity"
    func shell(_ c: String) -> [String] { ["-s", "192.0.2.10:5555", "shell", c] }

    func setup(settle: Double = 0.05) -> (FakeADBRunner, SafeLauncher) {
        let fake = FakeADBRunner()
        fake.always(shell("cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LEANBACK_LAUNCHER \(plex)"),
                    "priority=0\n\(component)\n")
        fake.always(shell("am start -n \(component)"), "Starting: Intent { cmp=\(component) }\n")
        let client = ADBClient(runner: fake)
        let launcher = SafeLauncher(client: client, address: tv,
                                    catalog: AppCatalog(client: client, address: tv),
                                    settleTimeout: settle, pollEvery: 0.005)
        return (fake, launcher)
    }

    @Test func inFrontWhenAppComesUp() async throws {
        let (fake, launcher) = setup(settle: 10)   // returns as soon as the app is in front
        fake.queue(shell(ForegroundApp.command), [Fixture.text("dumpsys-pin.txt"), Fixture.text("dumpsys-plex.txt")])
        #expect(try await launcher.launch(plex) == .inFront)
        #expect(fake.calls.allSatisfy { !$0.joined(separator: " ").contains("input ") })
    }

    @Test func blockedByPinSendsNoKeys() async throws {
        let (fake, launcher) = setup()
        fake.always(shell(ForegroundApp.command), Fixture.text("dumpsys-pin.txt"))
        let outcome = try await launcher.launch(plex)
        #expect(outcome == .blocked(ForegroundActivity(package: "com.amazon.tv.parentalcontrols", activity: ".PINManagementActivity")))
        #expect(fake.calls.allSatisfy { !$0.joined(separator: " ").contains("input ") })
    }

    @Test func notLaunchableWithoutComponent() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LEANBACK_LAUNCHER org.x"), "No activity found\n")
        fake.always(shell("cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER org.x"), "No activity found\n")
        let client = ADBClient(runner: fake)
        let launcher = SafeLauncher(client: client, address: tv, catalog: AppCatalog(client: client, address: tv))
        #expect(try await launcher.launch("org.x") == .notLaunchable)
    }

    /// The Settings tile: Fire TV's settings package has no launcher screen, so it opens Settings directly.
    @Test func settingsTileOpensSettingsScreen() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("am start -n com.amazon.tv.launcher/.ui.MainSettingsActivity"),
                    "Starting: Intent { cmp=com.amazon.tv.launcher/.ui.MainSettingsActivity }\n")
        let client = ADBClient(runner: fake)
        let launcher = SafeLauncher(client: client, address: tv, catalog: AppCatalog(client: client, address: tv))
        #expect(try await launcher.launch("com.amazon.tv.settings.v2") == .inFront)
        #expect(fake.calls == [shell("am start -n com.amazon.tv.launcher/.ui.MainSettingsActivity")])
    }
}
