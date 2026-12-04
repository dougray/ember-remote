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
