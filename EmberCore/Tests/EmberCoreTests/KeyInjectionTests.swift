import Testing
@testable import EmberCore

@Suite struct KeyInjectionTests {
    let tv = DeviceAddress(host: "192.0.2.10")
    func shell(_ c: String) -> [String] { ["-s", "192.0.2.10:5555", "shell", c] }
    func sendevent(_ dev: String, _ code: Int) -> String {
        "sendevent \(dev) 1 \(code) 1; sendevent \(dev) 0 0 0; sendevent \(dev) 1 \(code) 0; sendevent \(dev) 0 0 0"
    }

    /// From /system/usr/keylayout/amzkeyboard.kl on a Fire TV Edition TV.
    @Test func linuxCodesMatchFireTVLayout() {
        let expected: [RemoteKey: Int] = [
            .up: 103, .down: 108, .left: 105, .right: 106, .select: 353, .back: 158, .home: 172,
            .menu: 139, .playPause: 164, .play: 207, .pause: 201, .rewind: 168, .fastForward: 208,
            .volumeUp: 115, .volumeDown: 114, .mute: 113, .sleep: 142, .wake: 143,
        ]
        for k in RemoteKey.allCases { #expect(k.linuxCode == expected[k], "\(k)") }
    }

    @Test func findsDevicesByName() {
        let devices = InputDevices.parse(Fixture.text("getevent-pl.txt"))
        #expect(devices["amzkeyboard"] == "/dev/input/event4")
        #expect(devices["Amazon Fire TV Remote"] == "/dev/input/event5")
    }

    @Test func pressUsesFastPathWhenKeyboardDeviceExists() async throws {
        let fake = FakeADBRunner()
        fake.always(shell(InputDevices.command), Fixture.text("getevent-pl.txt"))
        fake.always(shell(sendevent("/dev/input/event4", 172)))
        fake.always(shell(sendevent("/dev/input/event4", 106)))
        let remote = RemoteController(client: ADBClient(runner: fake), address: tv)
        try await remote.press(.home)
        try await remote.press(.right)
        #expect(fake.calls.filter { $0.last!.contains("input keyevent") }.isEmpty)
        #expect(fake.calls(matching: shell(InputDevices.command)).count == 1)  // looked up once
    }

    @Test func fallsBackToInputWithoutDevice() async throws {
        let fake = FakeADBRunner()
        fake.always(shell(InputDevices.command), "add device 1: /dev/input/event0\n  name:     \"Some Remote\"\n")
        fake.always(shell("input keyevent 3"))
        try await RemoteController(client: ADBClient(runner: fake), address: tv).press(.home)
        #expect(fake.calls.last == shell("input keyevent 3"))
    }

    @Test func fallsBackAndStaysBackWhenSendeventFails() async throws {
        let fake = FakeADBRunner()
        fake.always(shell(InputDevices.command), Fixture.text("getevent-pl.txt"))
        fake.always(shell(sendevent("/dev/input/event4", 172)), "", exitCode: 1)
        fake.always(shell("input keyevent 3"))
        let remote = RemoteController(client: ADBClient(runner: fake), address: tv)
        try await remote.press(.home)
        try await remote.press(.home)
        #expect(fake.calls.filter { $0.last!.hasPrefix("sendevent") }.count == 1)
        #expect(fake.calls.filter { $0.last! == "input keyevent 3" }.count == 2)
    }
}
