import Testing
@testable import EmberCore

@Suite struct AutomationGateTests {
    let tv = DeviceAddress(host: "192.0.2.10")
    let plex = "com.plexapp.android"
    func shell(_ c: String) -> [String] { ["-s", "192.0.2.10:5555", "shell", c] }

    func gate(_ fake: FakeADBRunner) -> AutomationGate {
        fake.always(shell(InputDevices.command), "")
        let client = ADBClient(runner: fake)
        return AutomationGate(client: client, address: tv, remote: RemoteController(client: client, address: tv))
    }

    @Test func checksBeforeEveryKey() async throws {
        let fake = FakeADBRunner()
        fake.always(shell(ForegroundApp.command), Fixture.text("dumpsys-plex.txt"))
        fake.always(shell("input keyevent 20"))
        fake.always(shell("input keyevent 23"))
        try await gate(fake).pressAutomated([.down, .select], requiring: plex)
        let kinds = fake.calls.filter { $0.last! != InputDevices.command }
            .map { $0.last!.hasPrefix("input") ? "key" : "check" }
        #expect(kinds == ["check", "key", "check", "key"])
    }

    @Test func stopsWhenPinAppears() async {
        let fake = FakeADBRunner()
        fake.queue(shell(ForegroundApp.command), [Fixture.text("dumpsys-plex.txt"), Fixture.text("dumpsys-pin.txt")])
        fake.always(shell("input keyevent 20"))
        await #expect(throws: GateError.self) {
            try await gate(fake).pressAutomated([.down, .select], requiring: plex)
        }
        #expect(fake.calls.filter { $0.last!.hasPrefix("input") }.count == 1)
    }
}
