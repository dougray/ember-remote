import Testing
@testable import EmberCore

@Suite struct RemoteControllerTests {
    let tv = DeviceAddress(host: "192.0.2.10")
    func shell(_ cmd: String) -> [String] { ["-s", "192.0.2.10:5555", "shell", cmd] }

    @Test func pressSendsKeyevent() async throws {
        let fake = FakeADBRunner()
        fake.always(shell(InputDevices.command), "")
        fake.always(shell("input keyevent 3"))
        try await RemoteController(client: ADBClient(runner: fake), address: tv).press(.home)
        #expect(fake.calls.last == shell("input keyevent 3"))
    }

    /// Fire TV's main Settings screen, opened directly: the generic settings
    /// request bounces through Amazon's home screen, which Ember Home takes over.
    @Test func openSettingsOpensFireTVSettingsDirectly() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("am start -n com.amazon.tv.launcher/.ui.MainSettingsActivity"),
                    "Starting: Intent { cmp=com.amazon.tv.launcher/.ui.MainSettingsActivity }\n")
        try await RemoteController(client: ADBClient(runner: fake), address: tv).openSettings()
        #expect(fake.calls == [shell("am start -n com.amazon.tv.launcher/.ui.MainSettingsActivity")])
    }

    /// A TV without that screen gets the generic request instead.
    @Test func openSettingsFallsBackOnOtherTVs() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("am start -n com.amazon.tv.launcher/.ui.MainSettingsActivity"),
                    "Starting: Intent { cmp=com.amazon.tv.launcher/.ui.MainSettingsActivity }\nError type 3\nError: Activity class {com.amazon.tv.launcher/com.amazon.tv.launcher.ui.MainSettingsActivity} does not exist.\n")
        fake.always(shell("am start -a android.settings.SETTINGS"), "Starting: Intent { act=android.settings.SETTINGS }\n")
        try await RemoteController(client: ADBClient(runner: fake), address: tv).openSettings()
        #expect(fake.calls.last == shell("am start -a android.settings.SETTINGS"))
    }

    /// Power: Sleep when the TV is awake, Wake when it isn't (the toggle key
    /// didn't reliably turn this TV back on).
    @Test func powerSleepsAnAwakeTV() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("dumpsys power | grep -m1 mWakefulness"), "  mWakefulness=Awake\n")
        fake.always(shell("input keyevent 223"))
        try await RemoteController(client: ADBClient(runner: fake), address: tv).power()
        #expect(fake.calls.last == shell("input keyevent 223"))
    }

    @Test func powerWakesASleepingTV() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("dumpsys power | grep -m1 mWakefulness"), "  mWakefulness=Asleep\n")
        fake.always(shell("input keyevent 224"))
        try await RemoteController(client: ADBClient(runner: fake), address: tv).power()
        #expect(fake.calls.last == shell("input keyevent 224"))
    }

    @Test func typeChunksLongText() async throws {
        let fake = FakeADBRunner()
        let text = String(repeating: "a", count: 250)
        fake.always(shell("input text " + String(repeating: "a", count: 100)))
        fake.always(shell("input text " + String(repeating: "a", count: 50)))
        try await RemoteController(client: ADBClient(runner: fake), address: tv).type(text)
        #expect(fake.calls.count == 3)
    }

    @Test func typeRejectsBeforeSendingAnything() async {
        let fake = FakeADBRunner()
        await #expect(throws: TextEscapeError.unsupported("🔥")) {
            try await RemoteController(client: ADBClient(runner: fake), address: tv).type("ok 🔥")
        }
        #expect(fake.calls.isEmpty)
    }
}

@Suite struct RemoteControllerAppTests {
    let tv = DeviceAddress(host: "192.0.2.10")
    func shell(_ cmd: String) -> [String] { ["-s", "192.0.2.10:5555", "shell", cmd] }

    @Test func forceStopsForegroundApp() async throws {
        let fake = FakeADBRunner()
        fake.always(shell(ForegroundApp.command), Fixture.text("dumpsys-plex.txt"))
        fake.always(shell("am force-stop com.plexapp.android"))
        let stopped = try await RemoteController(client: ADBClient(runner: fake), address: tv).forceStopForegroundApp()
        #expect(stopped == "com.plexapp.android")
        #expect(fake.calls.last == shell("am force-stop com.plexapp.android"))
    }

    @Test func neverForceStopsHomeScreen() async throws {
        let fake = FakeADBRunner()
        fake.always(shell(ForegroundApp.command),
                    "  mResumedActivity: ActivityRecord{1 u0 com.amazon.tv.launcher/.ui.HomeActivity t1}\n")
        let stopped = try await RemoteController(client: ADBClient(runner: fake), address: tv).forceStopForegroundApp()
        #expect(stopped == nil)
        #expect(fake.calls.count == 1)
    }
}
