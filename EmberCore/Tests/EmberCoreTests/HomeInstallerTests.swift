import Foundation
import Testing
@testable import EmberCore

@Suite struct HomeConfigTests {
    @Test func matchesSharedFixture() throws {
        let raw = Fixture.data("home-config.json")
        let config = try JSONDecoder().decode(HomeConfig.self, from: raw)
        #expect(config.apps.map(\.package) == ["org.example.plex", "org.example.tube", "org.example.gone"])
        #expect(config.games == [HomeEntry(package: "org.example.game", label: "A Game")])
        #expect(config.kids == false)
        let again = try config.encoded()
        #expect(String(decoding: again, as: UTF8.self) == String(decoding: raw, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

@Suite struct HomeProfileEncodingTests {
    @Test func profilesEncodeIdAndName() throws {
        var c = HomeConfig(apps: [], games: [])
        c.profiles = [HomeProfile(id: 10, name: "Kid")]
        #expect(String(decoding: try c.encoded(), as: UTF8.self) == #"{"apps":[],"games":[],"profiles":[{"id":10,"name":"Kid"}],"version":1}"#)
    }

    @Test func accentEncodesWhenSet() throws {
        var c = HomeConfig(apps: [], games: [])
        c.accent = "blue"
        #expect(String(decoding: try c.encoded(), as: UTF8.self) == #"{"accent":"blue","apps":[],"games":[],"version":1}"#)
    }
}

@Suite struct HomeConfigOptionTests {
    @Test func optionsEncodeOnlyWhenSet() throws {
        var c = HomeConfig(apps: [], games: [])
        #expect(String(decoding: try c.encoded(), as: UTF8.self) == #"{"apps":[],"games":[],"version":1}"#)
        c.tileHeight = 0.1; c.inputs = "hdmi"; c.extras = false
        #expect(String(decoding: try c.encoded(), as: UTF8.self) == #"{"apps":[],"extras":false,"games":[],"inputs":"hdmi","tileHeight":0.1,"version":1}"#)
    }
}

@Suite struct HomeProfilesTests {
    let owner = TVUser(id: 0, name: "Owner"), kid = TVUser(id: 10, name: "Kid")

    @Test func listsTheOtherProfiles() {
        let c = HomeConfig(apps: [], games: [])
        #expect(c.forProfile(kid, among: [owner, kid]).profiles == [HomeProfile(id: 0, name: "Owner")])
        #expect(c.forProfile(owner, among: [owner, kid]).profiles == [HomeProfile(id: 10, name: "Kid")])
    }

    /** One profile only: no Profiles row at all. */
    @Test func aloneMeansNoRow() throws {
        let c = HomeConfig(apps: [], games: []).forProfile(owner, among: [owner])
        #expect(c.profiles == nil)
        #expect(!String(decoding: try c.encoded(), as: UTF8.self).contains("profiles"))
    }
}

@Suite struct HomeInstallerTests {
    let tv = DeviceAddress(host: "192.0.2.10")
    func shell(_ c: String) -> [String] { ["-s", "192.0.2.10:5555", "shell", c] }
    let svc = HomeInstaller.service
    let owner = TVUser(id: 0, name: "Owner"), kid = TVUser(id: 10, name: "Kid")

    func installer(_ fake: FakeADBRunner) -> HomeInstaller { HomeInstaller(client: ADBClient(runner: fake), address: tv) }

    @Test func parsesUsers() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("pm list users"), Fixture.text("pm-list-users.txt"))
        let users = try await installer(fake).users()
        #expect(users == [owner, kid])
    }

    /// A new profile config is a normal profile; the owner switches kids on.
    @Test func newConfigIsNotKids() throws {
        let c = HomeConfig.newProfile(apps: [], games: []).forProfile(kid, among: [owner, kid])
        #expect(c.kids == false)
    }

    /// A config saved before the switch existed keeps the old rule when pushed.
    @Test func savedConfigWithoutKidsKeepsOldRule() throws {
        let old = HomeConfig(apps: [], games: [])
        #expect(old.forProfile(kid, among: [owner, kid]).kids == true)
        #expect(old.forProfile(owner, among: [owner, kid]).kids == false)
    }

    @Test func installsForEveryUser() async throws {
        let fake = FakeADBRunner()
        fake.always(["-s", "192.0.2.10:5555", "install", "-r", "/tmp/EmberHome.apk"], "Success\n")
        fake.always(shell("pm install-existing --user 10 org.embertv.home"), "Package org.embertv.home installed for user: 10\n")
        fake.always(shell("pm grant --user 0 org.embertv.home android.permission.WRITE_SECURE_SETTINGS"))
        fake.always(shell("pm grant --user 10 org.embertv.home android.permission.WRITE_SECURE_SETTINGS"))
        fake.always(shell("settings --user 0 get secure enabled_accessibility_services"), "null\n")
        fake.always(shell("settings --user 10 get secure enabled_accessibility_services"), "null\n")
        try await installer(fake).install(apk: URL(fileURLWithPath: "/tmp/EmberHome.apk"), users: [owner, kid])
        #expect(fake.calls.map { $0.joined(separator: " ") } == [
            "-s 192.0.2.10:5555 shell settings --user 0 get secure enabled_accessibility_services",
            "-s 192.0.2.10:5555 shell settings --user 10 get secure enabled_accessibility_services",
            "-s 192.0.2.10:5555 install -r /tmp/EmberHome.apk",
            "-s 192.0.2.10:5555 shell pm install-existing --user 10 org.embertv.home",
            "-s 192.0.2.10:5555 shell pm grant --user 0 org.embertv.home android.permission.WRITE_SECURE_SETTINGS",
            "-s 192.0.2.10:5555 shell pm grant --user 10 org.embertv.home android.permission.WRITE_SECURE_SETTINGS",
        ])
    }

    /// Updating Ember Home makes Fire OS drop its takeover service. Where it was
    /// on, the update turns it back on, so Home still opens Ember Home.
    @Test func updateTurnsTakeoverBackOn() async throws {
        let fake = FakeADBRunner()
        let svc = "org.embertv.home/org.embertv.home.HomeGuardService"
        fake.always(["-s", "192.0.2.10:5555", "install", "-r", "/tmp/EmberHome.apk"], "Success\n")
        fake.always(shell("pm grant --user 0 org.embertv.home android.permission.WRITE_SECURE_SETTINGS"))
        fake.always(shell("settings --user 0 get secure enabled_accessibility_services"), "\(svc)\n")
        fake.always(shell("settings --user 0 delete secure enabled_accessibility_services"))
        fake.always(shell("settings --user 0 put secure enabled_accessibility_services '\(svc)'"))
        fake.always(shell("settings --user 0 put secure accessibility_enabled 1"))
        try await installer(fake).install(apk: URL(fileURLWithPath: "/tmp/EmberHome.apk"), users: [owner])
        let calls = fake.calls.map { $0.joined(separator: " ") }
        let off = calls.firstIndex(of: "-s 192.0.2.10:5555 shell settings --user 0 delete secure enabled_accessibility_services")
        let on = calls.firstIndex(of: "-s 192.0.2.10:5555 shell settings --user 0 put secure enabled_accessibility_services '\(svc)'")
        let installed = calls.firstIndex(of: "-s 192.0.2.10:5555 install -r /tmp/EmberHome.apk")
        #expect(installed != nil && off != nil && on != nil)
        if let installed, let off, let on { #expect(installed < off && off < on) }
    }

    /// The grant only lets Ember Home repair its own takeover; a TV that
    /// refuses it still gets Ember Home.
    @Test func refusedGrantDoesNotFailInstall() async throws {
        let fake = FakeADBRunner()
        fake.always(["-s", "192.0.2.10:5555", "install", "-r", "/tmp/EmberHome.apk"], "Success\n")
        fake.alwaysFail(shell("pm grant --user 0 org.embertv.home android.permission.WRITE_SECURE_SETTINGS"),
                        .failed("java.lang.SecurityException: grant refused"))
        try await installer(fake).install(apk: URL(fileURLWithPath: "/tmp/EmberHome.apk"), users: [owner])
    }

    @Test func enableAppendsToExistingServices() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("settings --user 0 get secure enabled_accessibility_services"), "com.other/.Svc\n")
        fake.always(shell("settings --user 0 put secure enabled_accessibility_services 'com.other/.Svc:\(svc)'"))
        fake.always(shell("settings --user 0 put secure accessibility_enabled 1"))
        try await installer(fake).enableTakeover(user: owner)
        #expect(fake.calls.contains(shell("settings --user 0 put secure enabled_accessibility_services 'com.other/.Svc:\(svc)'")))
        #expect(fake.calls.contains(shell("settings --user 0 put secure accessibility_enabled 1")))
    }

    @Test func enableFromNothing() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("settings --user 10 get secure enabled_accessibility_services"), "null\n")
        fake.always(shell("settings --user 10 put secure enabled_accessibility_services '\(svc)'"))
        fake.always(shell("settings --user 10 put secure accessibility_enabled 1"))
        try await installer(fake).enableTakeover(user: kid)
        #expect(fake.calls.contains(shell("settings --user 10 put secure enabled_accessibility_services '\(svc)'")))
    }

    @Test func enableIsIdempotent() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("settings --user 0 get secure enabled_accessibility_services"), "com.other/.Svc:\(svc)\n")
        fake.always(shell("settings --user 0 put secure accessibility_enabled 1"))
        try await installer(fake).enableTakeover(user: owner)
        #expect(!fake.calls.contains { $0.last!.contains("put secure enabled_accessibility_services") })
    }

    @Test func disableRemovesOnlyOurs() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("settings --user 0 get secure enabled_accessibility_services"), "com.other/.Svc:\(svc)\n")
        fake.always(shell("settings --user 0 put secure enabled_accessibility_services 'com.other/.Svc'"))
        try await installer(fake).disableTakeover(user: owner)
        #expect(fake.calls.contains(shell("settings --user 0 put secure enabled_accessibility_services 'com.other/.Svc'")))
        #expect(!fake.calls.contains { $0.last!.contains("accessibility_enabled") })
    }

    @Test func disableLastServiceTurnsAccessibilityOff() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("settings --user 0 get secure enabled_accessibility_services"), "\(svc)\n")
        fake.always(shell("settings --user 0 delete secure enabled_accessibility_services"))
        fake.always(shell("settings --user 0 put secure accessibility_enabled 0"))
        try await installer(fake).disableTakeover(user: owner)
        #expect(fake.calls.contains(shell("settings --user 0 put secure accessibility_enabled 0")))
    }

    @Test func turnOnSendsRowsBeforeEnabling() async throws {
        let fake = FakeADBRunner()
        let config = HomeConfig(apps: [], games: [])
        let b64 = try config.encoded().base64EncodedString()
        let dir = "/storage/emulated/10/Android/data/org.embertv.home/files"
        fake.always(shell("mkdir -p \(dir) && echo \(b64) | base64 -d > \(dir)/home.json.tmp && mv -f \(dir)/home.json.tmp \(dir)/home.json"))
        fake.always(shell("settings --user 10 get secure enabled_accessibility_services"), "null\n")
        fake.always(shell("settings --user 10 put secure enabled_accessibility_services '\(svc)'"))
        fake.always(shell("settings --user 10 put secure accessibility_enabled 1"))
        try await installer(fake).turnOn(user: kid, config: config)
        let kinds = fake.calls.map { $0.last!.hasPrefix("mkdir") ? "push" : "settings" }
        #expect(kinds.first == "push")
        #expect(kinds.count == 4)
    }

    @Test func statusOffWhenEnabledButNotRunning() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("pm list packages --user 0 org.embertv.home"), "package:org.embertv.home\n")
        fake.always(shell("settings --user 0 get secure enabled_accessibility_services"), "\(svc)\n")
        fake.always(shell("dumpsys accessibility"), Fixture.text("dumpsys-accessibility-unbound.txt"))
        #expect(try await installer(fake).status(user: owner) == .off)
    }

    @Test func statusReportsServiceOff() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("pm list packages --user 0 org.embertv.home"), "package:org.embertv.home\n")
        fake.always(shell("settings --user 0 get secure enabled_accessibility_services"), "com.other/.Svc\n")
        fake.always(shell("pm list packages --user 10 org.embertv.home"), "")
        #expect(try await installer(fake).status(user: owner) == .off)
        #expect(try await installer(fake).status(user: kid) == .notInstalled)
    }

    @Test func statusOn() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("pm list packages --user 0 org.embertv.home"), "package:org.embertv.home\n")
        fake.always(shell("settings --user 0 get secure enabled_accessibility_services"), "\(svc)\n")
        fake.always(shell("dumpsys accessibility"), Fixture.text("dumpsys-accessibility.txt"))
        #expect(try await installer(fake).status(user: owner) == .on)
    }

    @Test func pushWritesPerUserPath() async throws {
        let fake = FakeADBRunner()
        let config = HomeConfig(apps: [HomeEntry(package: "org.example.plex", label: "Plex's \"Best\"")], games: [])
        let b64 = try config.encoded().base64EncodedString()
        let dir = "/storage/emulated/10/Android/data/org.embertv.home/files"
        fake.always(shell("mkdir -p \(dir) && echo \(b64) | base64 -d > \(dir)/home.json.tmp && mv -f \(dir)/home.json.tmp \(dir)/home.json"))
        try await installer(fake).push(config, user: kid)
        #expect(fake.calls.count == 1)
        #expect(fake.calls[0].last!.contains("/storage/emulated/10/"))
        #expect(fake.calls[0].last!.hasSuffix("mv -f \(dir)/home.json.tmp \(dir)/home.json"))
    }

    /// Fire OS creates Ember Home's folder in a profile only once Ember Home
    /// has run there, so the first push into a fresh kids profile is refused.
    @Test func pushIntoUnopenedProfileExplains() async throws {
        let fake = FakeADBRunner()
        let config = HomeConfig(apps: [], games: [])
        let b64 = try config.encoded().base64EncodedString()
        let dir = "/storage/emulated/10/Android/data/org.embertv.home/files"
        fake.alwaysFail(shell("mkdir -p \(dir) && echo \(b64) | base64 -d > \(dir)/home.json.tmp && mv -f \(dir)/home.json.tmp \(dir)/home.json"),
                        .failed("mkdir: '/storage/emulated/10/Android/data/org.embertv.home': Permission denied"))
        await #expect(throws: HomeSetupError.profileNotOpened(name: "Kid")) {
            try await installer(fake).push(config, user: kid)
        }
        #expect(HomeSetupError.profileNotOpened(name: "Kid").userMessage
                == "Switch the TV to Kid once, so Ember Home can set itself up there. Then come back and try again.")
    }

    @Test func setsProfilePinInThatProfile() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("am broadcast --user 10 --include-stopped-packages -a org.embertv.home.SET_PIN -n org.embertv.home/.PinReceiver --es pin 2468"),
                    "Broadcasting: Intent { act=org.embertv.home.SET_PIN }\nBroadcast completed: result=0, data=\"pin set\"\n")
        try await installer(fake).setProfilePin("2468", user: kid)
    }

    @Test func pinMustBeFourToEightDigits() async throws {
        let fake = FakeADBRunner()
        for bad in ["123", "123456789", "12a4", "1 2 3 4", "1234; reboot"] {
            await #expect(throws: HomeSetupError.badPin) { try await installer(fake).setProfilePin(bad, user: kid) }
        }
        #expect(fake.calls.isEmpty)
    }

    /** No answer from Ember Home: that profile hasn't run it yet. */
    @Test func pinIntoUnopenedProfileExplains() async throws {
        let fake = FakeADBRunner()
        fake.always(shell("am broadcast --user 10 --include-stopped-packages -a org.embertv.home.SET_PIN -n org.embertv.home/.PinReceiver --es pin 2468"),
                    "Broadcasting: Intent { act=org.embertv.home.SET_PIN }\nBroadcast completed: result=0\n")
        await #expect(throws: HomeSetupError.profileNotOpened(name: "Kid")) {
            try await installer(fake).setProfilePin("2468", user: kid)
        }
    }
}
