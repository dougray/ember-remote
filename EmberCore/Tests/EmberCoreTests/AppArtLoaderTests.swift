import Foundation
import Testing
@testable import EmberCore

struct FakeBadging: BadgingTool {
    let output: String
    func badging(apk: URL) async throws -> String {
        // The stand-in APK must hold exactly the two files aapt needs.
        let r = ZipReader(reader: LocalRangeReader(url: apk), path: "x")
        let names = try await r.entries().map(\.name).sorted()
        guard names == ["AndroidManifest.xml", "resources.arsc"] else { throw ZipError.notAZip }
        return output
    }
}

@Suite struct AppArtLoaderTests {
    let banner = Data((0..<500).map { UInt8($0 % 200) })

    func loader(_ zip: URL, badging: String) -> AppArtLoader {
        let fake = FakeADBRunner()
        fake.always(["-s", "192.0.2.10:5555", "shell", "pm path org.example.skycourier"],
                    "package:/data/app/sc==/base.apk\n")
        return AppArtLoader(client: ADBClient(runner: fake), address: DeviceAddress(host: "192.0.2.10"),
                            reader: LocalRangeReader(url: zip), badging: FakeBadging(output: badging))
    }

    @Test func loadsLabelAndBanner() async throws {
        let zip = try makeZip(["AndroidManifest.xml": Data("m".utf8), "resources.arsc": Data("r".utf8),
                               "res/drawable-xhdpi-v4/tv_banner.png": banner, "classes.dex": Data(count: 4000)])
        let art = try await loader(zip, badging: Fixture.text("badging-with-banner.txt")).load("org.example.skycourier")
        #expect(art.label == "Sky Courier")
        #expect(art.image == banner)
        #expect(art.isBanner)
        #expect(art.apkPath == "/data/app/sc==/base.apk")
    }

    @Test func labelOnlyWhenNoBitmap() async throws {
        let zip = try makeZip(["AndroidManifest.xml": Data("m".utf8), "resources.arsc": Data("r".utf8)])
        let art = try await loader(zip, badging: Fixture.text("badging-with-banner.txt")).load("org.example.skycourier")
        #expect(art.label == "Sky Courier")
        #expect(art.image == nil)
    }
}

@Suite struct AaptLocatorTests {
    @Test func prefersEnvThenNewestBuildTools() {
        let sdk = "/opt/homebrew/share/android-commandlinetools/build-tools"
        #expect(AaptBadgingTool.locate(env: ["EMBER_AAPT": "/x/aapt"], buildTools: [], fileExists: { _ in true }) == "/x/aapt")
        let found = AaptBadgingTool.locate(env: [:], buildTools: ["35.0.0", "37.0.0", "36.0.0"],
                                           fileExists: { $0 == "\(sdk)/36.0.0/aapt" || $0 == "\(sdk)/35.0.0/aapt" })
        #expect(found == "\(sdk)/36.0.0/aapt")
        #expect(AaptBadgingTool.locate(env: [:], buildTools: [], fileExists: { _ in false }) == nil)
    }
}
