import Foundation
import Testing
@testable import EmberCore

@Suite struct ADBClientTests {
    let tv = DeviceAddress(host: "192.0.2.10")
    let connect = ["connect", "192.0.2.10:5555"]
    let devices = ["devices"]

    @Test func connectedWhenDeviceListed() async {
        let fake = FakeADBRunner()
        fake.always(connect, "connected to 192.0.2.10:5555\n")
        fake.always(devices, Fixture.text("adb-devices-ok.txt"))
        #expect(await ADBClient(runner: fake).connect(tv) == .connected)
    }

    @Test func needsAllowWhenUnauthorized() async {
        let fake = FakeADBRunner()
        fake.always(connect, "failed to authenticate to 192.0.2.10:5555\n")
        fake.always(devices, Fixture.text("adb-devices-unauthorized.txt"))
        #expect(await ADBClient(runner: fake).connect(tv) == .needsAllowOnTV)
    }

    @Test func unreachableCarriesReason() async {
        let fake = FakeADBRunner()
        fake.always(connect, "failed to connect to '192.0.2.10:5555': Connection refused\n", exitCode: 1)
        guard case .unreachable(let why) = await ADBClient(runner: fake).connect(tv) else {
            Issue.record("expected unreachable"); return
        }
        #expect(why.contains("Connection refused"))
        #expect(fake.calls(matching: devices).isEmpty)
    }

    @Test func offlineIsUnreachable() async {
        let fake = FakeADBRunner()
        fake.always(connect, "already connected to 192.0.2.10:5555\n")
        fake.always(devices, Fixture.text("adb-devices-offline.txt"))
        #expect(await ADBClient(runner: fake, settlePoll: 0.01, settleTimeout: 0.05).connect(tv) == .unreachable("offline"))
    }

    @Test func connectTimeoutIsUnreachable() async {
        let fake = FakeADBRunner()
        fake.alwaysFail(connect, .timedOut(seconds: 5))
        guard case .unreachable = await ADBClient(runner: fake).connect(tv) else {
            Issue.record("expected unreachable"); return
        }
    }

    @Test func missingADBIsItsOwnState() async {
        let fake = FakeADBRunner()
        fake.alwaysFail(connect, .adbNotFound)
        #expect(await ADBClient(runner: fake).connect(tv) == .adbMissing)
    }

    @Test(arguments: ["connecting", "authorizing"])
    func transientStatesSettle(_ transient: String) async {
        let fake = FakeADBRunner()
        fake.always(connect, "connected to 192.0.2.10:5555\n")
        fake.queue(devices, ["List of devices attached\n192.0.2.10:5555\t\(transient)\n",
                             Fixture.text("adb-devices-ok.txt")])
        #expect(await ADBClient(runner: fake, settlePoll: 0.01).connect(tv) == .connected)
    }

    @Test func waitThroughTransientThenAllow() async {
        let fake = FakeADBRunner()
        fake.queue(devices, ["List of devices attached\n192.0.2.10:5555\tauthorizing\n",
                             Fixture.text("adb-devices-unauthorized.txt"),
                             Fixture.text("adb-devices-ok.txt")])
        #expect(await ADBClient(runner: fake).waitForAuthorization(tv, pollEvery: 0.01) == .connected)
    }

    @Test func waitKeepsPollingPastAMinuteByDefault() async {
        // No giveUpAfter: polls until allowed or cancelled.
        let fake = FakeADBRunner()
        fake.always(devices, Fixture.text("adb-devices-unauthorized.txt"))
        let t = Task { await ADBClient(runner: fake).waitForAuthorization(tv, pollEvery: 0.01) }
        await eventually { fake.calls(matching: devices).count > 5 }
        t.cancel()
        _ = await t.value
        #expect(fake.calls(matching: devices).count > 5)
    }

    @Test func shellReconnectsOnceWhenDeviceDropped() async throws {
        let fake = FakeADBRunner()
        let cmd = ["-s", "192.0.2.10:5555", "shell", "getprop"]
        fake.queueResults(cmd, [.success(.init(stdout: Data(), stderr: "error: device '192.0.2.10:5555' not found", exitCode: 1)),
                                .success(.init(stdout: Data("ok".utf8), stderr: "", exitCode: 0))])
        fake.always(connect, "connected to 192.0.2.10:5555\n")
        fake.always(devices, Fixture.text("adb-devices-ok.txt"))
        #expect(try await ADBClient(runner: fake).shell(tv, "getprop") == "ok")
        #expect(fake.calls(matching: connect).count == 1)
    }

    @Test func waitForAuthorizationPollsUntilAllowed() async {
        let fake = FakeADBRunner()
        fake.queue(devices, [Fixture.text("adb-devices-unauthorized.txt"),
                             Fixture.text("adb-devices-unauthorized.txt"),
                             Fixture.text("adb-devices-ok.txt")])
        let state = await ADBClient(runner: fake).waitForAuthorization(tv, pollEvery: 0.01, giveUpAfter: 5)
        #expect(state == .connected)
        #expect(fake.calls(matching: devices).count == 3)
    }

    @Test func waitForAuthorizationGivesUp() async {
        let fake = FakeADBRunner()
        fake.always(devices, Fixture.text("adb-devices-unauthorized.txt"))
        let state = await ADBClient(runner: fake).waitForAuthorization(tv, pollEvery: 0.01, giveUpAfter: 0.05)
        #expect(state == .needsAllowOnTV)
    }

    @Test func shellRethrowsTimeout() async {
        let fake = FakeADBRunner()
        fake.alwaysFail(["-s", "192.0.2.10:5555", "shell", "getprop"], .timedOut(seconds: 5))
        await #expect(throws: ADBError.timedOut(seconds: 5)) {
            _ = try await ADBClient(runner: fake).shell(tv, "getprop")
        }
    }

    @Test func shellDeviceNotFoundIsUnreachable() async {
        let fake = FakeADBRunner()
        fake.always(["-s", "192.0.2.10:5555", "shell", "getprop"],
                    "", exitCode: 1)
        await #expect(throws: ADBError.self) {
            _ = try await ADBClient(runner: fake).shell(tv, "getprop")
        }
    }

    @Test func installReportsFailureReason() async {
        let fake = FakeADBRunner()
        let apk = URL(fileURLWithPath: "/tmp/game.apk")
        fake.always(["-s", "192.0.2.10:5555", "install", "-r", "/tmp/game.apk"],
                    "Performing Streamed Install\nadb: failed to install /tmp/game.apk: Failure [INSTALL_FAILED_VERSION_DOWNGRADE]\n",
                    exitCode: 1)
        await #expect(throws: ADBError.failed("Failure [INSTALL_FAILED_VERSION_DOWNGRADE]")) {
            try await ADBClient(runner: fake).install(tv, apk: apk)
        }
    }

    @Test func installSucceeds() async throws {
        let fake = FakeADBRunner()
        fake.always(["-s", "192.0.2.10:5555", "install", "-r", "/tmp/game.apk"],
                    "Performing Streamed Install\nSuccess\n")
        try await ADBClient(runner: fake).install(tv, apk: URL(fileURLWithPath: "/tmp/game.apk"))
    }

    @Test func screencapReturnsRawBytes() async throws {
        let fake = FakeADBRunner()
        let args = ["-s", "192.0.2.10:5555", "exec-out", "screencap", "-p"]
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 9])
        fake.always(args, data: png)
        let data = try await ADBClient(runner: fake).screencap(tv)
        #expect(data == png)
        #expect(fake.calls == [args])
    }

    @Test func screencapDropsFireOSDebugPrefix() async throws {
        let fake = FakeADBRunner()
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3]
        let junk = Data("Init wrapper sys mutex successful. Pid:14674\n".utf8)
        fake.always(["-s", "192.0.2.10:5555", "exec-out", "screencap", "-p"], data: junk + Data(png))
        #expect(try await ADBClient(runner: fake).screencap(tv) == Data(png))
    }

    @Test func screencapWithoutPNGFails() async {
        let fake = FakeADBRunner()
        fake.always(["-s", "192.0.2.10:5555", "exec-out", "screencap", "-p"], "Init wrapper sys mutex successful.\n")
        await #expect(throws: ADBError.self) { _ = try await ADBClient(runner: fake).screencap(tv) }
    }

    @Test func deviceModelIsTrimmed() async throws {
        let fake = FakeADBRunner()
        fake.always(["-s", "192.0.2.10:5555", "shell", "getprop ro.product.model"], "Fire TV Edition\r\n")
        #expect(try await ADBClient(runner: fake).deviceModel(tv) == "Fire TV Edition")
    }

    /// The name the owner gave the TV (Settings › My Fire TV › About), not its model code.
    @Test func deviceNameIsTheTVsOwnName() async throws {
        let fake = FakeADBRunner()
        fake.always(["-s", "192.0.2.10:5555", "shell", "settings get global device_name"], "Den TV\n")
        #expect(try await ADBClient(runner: fake).deviceName(tv) == "Den TV")
    }

    @Test func deviceNameFallsBackToModel() async throws {
        let fake = FakeADBRunner()
        fake.always(["-s", "192.0.2.10:5555", "shell", "settings get global device_name"], "null\n")
        fake.always(["-s", "192.0.2.10:5555", "shell", "getprop ro.product.model"], "AFTEXAMPLE\n")
        #expect(try await ADBClient(runner: fake).deviceName(tv) == "AFTEXAMPLE")
    }
}
