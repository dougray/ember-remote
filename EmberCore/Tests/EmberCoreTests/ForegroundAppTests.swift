import Testing
@testable import EmberCore

@Suite struct ForegroundAppTests {
    @Test func parsesAndroid9() {
        #expect(ForegroundApp.parse(Fixture.text("dumpsys-plex.txt")) ==
                ForegroundActivity(package: "com.plexapp.android",
                                   activity: "com.plexapp.plex.activities.SplashActivity"))
    }

    @Test func parsesNewerFormat() {
        #expect(ForegroundApp.parse(Fixture.text("dumpsys-android13.txt")) ==
                ForegroundActivity(package: "com.netflix.ninja", activity: ".MainActivity"))
    }

    @Test func emptyIsNil() {
        #expect(ForegroundApp.parse("") == nil)
        #expect(ForegroundApp.parse("garbage\nmore") == nil)
    }

    @Test func focusedWindowFromAnotherAppWins() {
        let out = Fixture.text("dumpsys-plex.txt") +
            "  mCurrentFocus=Window{9f u0 com.amazon.tv.parentalcontrols/com.amazon.tv.parentalcontrols.PinActivity}\n"
        #expect(ForegroundApp.parse(out)?.package == "com.amazon.tv.parentalcontrols")
    }

    @Test func focusOnSameAppOrSystemWindowKeepsResumed() {
        let same = Fixture.text("dumpsys-plex.txt") +
            "  mCurrentFocus=Window{9f u0 com.plexapp.android/tv.plex.app.MainActivity}\n"
        #expect(ForegroundApp.parse(same)?.package == "com.plexapp.android")
        let ime = Fixture.text("dumpsys-plex.txt") + "  mCurrentFocus=Window{9f u0 InputMethod}\n"
        #expect(ForegroundApp.parse(ime)?.package == "com.plexapp.android")
    }

    @Test func currentAsksTheTV() async throws {
        let fake = FakeADBRunner()
        fake.always(["-s", "192.0.2.10:5555", "shell", ForegroundApp.command], Fixture.text("dumpsys-pin.txt"))
        let fg = try await ForegroundApp.current(client: ADBClient(runner: fake), address: DeviceAddress(host: "192.0.2.10"))
        #expect(fg?.package == "com.amazon.tv.parentalcontrols")
    }
}
