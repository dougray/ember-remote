import Foundation
import Security
import Testing
@testable import EmberCore

/// Opt-in: the iPhone's ADB engine against a real TV, read-only (no key
/// presses). EMBER_TV=host:port; EMBER_LINK_APK=an APK safe to reinstall.
/// The key is this Mac's own test key in the Keychain (the same code path as
/// the iPhone): the first run, the TV asks to Allow it.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["EMBER_TV"] != nil))
struct NativeRealTVTests {
    let env = ProcessInfo.processInfo.environment
    var serial: String { env["EMBER_TV"]! }
    var tv: DeviceAddress { DeviceAddress(parsing: serial)! }

    func runner() throws -> NativeADBRunner {
        NativeADBRunner(keys: try ADBKeys.loadOrCreate(tag: "org.embertv.adbkey.mac-test"))
    }

    /// First: connect and wait (up to 2 minutes) for someone to tap Allow on the TV.
    @Test func a_allowedOnTheTV() async throws {
        let client = ADBClient(runner: try runner())
        var state = await client.connect(tv)
        if state == .needsAllowOnTV { state = await client.waitForAuthorization(tv, giveUpAfter: 120) }
        #expect(state == .connected)
    }

    @Test func connectsRunsCommandsAndScreenshots() async throws {
        let r = try runner()
        let client = ADBClient(runner: r)
        #expect(await client.connect(tv) == .connected)
        #expect(try await r.run(["devices"], timeout: 5).text.contains("\(serial)\tdevice"))
        let model = try await client.shell(tv, "getprop ro.product.model").trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(!model.isEmpty)
        let bad = try await r.run(["-s", serial, "shell", "ls /no-such-dir"], timeout: 5)
        #expect(bad.exitCode != 0)
        let png = try await client.screencap(tv)
        #expect(png.count > 10_000)
        #expect(png.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
        #expect(try await r.run(["-s", serial, "get-state"], timeout: 5).text.contains("device"))
    }

    @Test func liveViewStreams() async throws {
        let r = try runner()
        #expect(await ADBClient(runner: r).connect(tv) == .connected)
        let stream = ScreenStream(runner: r, address: tv, probe: nil)
        let units = try await withDeadline(8) {
            var n = 0
            for try await _ in stream.nalUnits() { n += 1; if n >= 3 { break } }
            return n
        }
        #expect(units >= 1)
    }

    @Test func readsPlexArt() async throws {
        let r = try runner()
        let client = ADBClient(runner: r)
        #expect(await client.connect(tv) == .connected)
        let art = try await AppArtLoader(client: client, address: tv, badging: NativeBadging()).load("com.plexapp.android")
        #expect(art.label == "Plex")
        #expect(art.image != nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["EMBER_LINK_APK"] != nil))
    func installsAnApk() async throws {
        let r = try runner()
        let client = ADBClient(runner: r)
        #expect(await client.connect(tv) == .connected)
        try await client.install(tv, apk: URL(fileURLWithPath: env["EMBER_LINK_APK"]!))
    }
}
