import Foundation
import Testing
@testable import EmberCore

@Suite struct NativeBadgingTests {
    /// What `aapt dump badging` prints for each of our APKs (captured with aapt 37).
    static let aapt: [String: String] = [
        "receiver": "application: label='Ember Receiver' icon='res/mipmap-mdpi-v4/ic_launcher.png' banner='res/drawable-xhdpi-v4/tv_banner.png'",
        "home": "application: label='Ember Home' icon='res/mipmap-mdpi-v4/ic_launcher.png' banner='res/drawable-xhdpi-v4/tv_banner.png'",
        "link": "application: label='Ember Link' icon='res/mipmap-mdpi-v4/ic_launcher.png' banner='res/drawable-xhdpi-v4/tv_banner.png'",
    ]

    static func parts(_ name: String) -> (manifest: Data, arsc: Data) {
        (Fixture.data("apk-\(name)-manifest.axml"), Fixture.data("apk-\(name)-resources.arsc"))
    }

    @Test(arguments: ["receiver", "home", "link"])
    func matchesAapt(_ name: String) throws {
        let p = Self.parts(name)
        let native = Badging.parse(try NativeBadging.badging(manifest: p.manifest, arsc: p.arsc))
        let aapt = Badging.parse(Self.aapt[name]!)
        #expect(native.label == aapt.label)
        #expect(native.banner == aapt.banner)
        #expect(native.icon.map(ArtPicker.baseName) == aapt.icon.map(ArtPicker.baseName))
    }

    /// The sharpest real image, picked straight from the resource table:
    /// apps that rename their files (Plex, Hoopla, Xumo) can't be matched up
    /// by file name later, and their default is often an XML vector.
    @Test func picksTheSharpestBitmap() throws {
        let p = Self.parts("receiver")
        let b = Badging.parse(try NativeBadging.badging(manifest: p.manifest, arsc: p.arsc))
        #expect(b.icon == "res/mipmap-xxxhdpi-v4/ic_launcher.png")
    }

    @Test func readsReceiverLabelAndBanner() throws {
        let p = Self.parts("receiver")
        let b = Badging.parse(try NativeBadging.badging(manifest: p.manifest, arsc: p.arsc))
        #expect(b.label == "Ember Receiver")
        #expect(b.banner?.hasSuffix("tv_banner.png") == true)
        #expect(b.icon?.hasPrefix("res/mipmap-") == true)
        #expect(b.icon?.hasSuffix(".png") == true)
    }

    @Test func axmlRejectsGarbage() {
        let arsc = Self.parts("receiver").arsc
        #expect(throws: (any Error).self) { try NativeBadging.badging(manifest: Data("not xml".utf8), arsc: arsc) }
        #expect(throws: (any Error).self) { try NativeBadging.badging(manifest: Data(repeating: 0xff, count: 4096), arsc: arsc) }
        var cut = Self.parts("receiver").manifest
        cut = cut.prefix(cut.count / 2)
        #expect(throws: (any Error).self) { try NativeBadging.badging(manifest: cut, arsc: arsc) }
    }

    /// The icon's resource id resolves to every density the APK ships.
    @Test func arscResolvesDensityVariants() throws {
        let p = Self.parts("receiver")
        let manifest = try AXML(p.manifest)
        let iconRef = try #require(manifest.applicationAttribute(AXML.iconAttr))
        guard case .reference(let id) = iconRef else { Issue.record("icon isn't a reference"); return }
        let table = try ARSC(p.arsc)
        let paths = Set(table.values(for: id).compactMap { v -> String? in if case .string(let s) = v.value { s } else { nil } })
        #expect(paths == Set(["mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"].map { "res/mipmap-\($0)-v4/ic_launcher.png" }))
    }

    struct Broken: BadgingTool { func badging(apk: URL) async throws -> String { throw ADBError.failed("unreadable") } }
    struct Fixed: BadgingTool { let text: String; func badging(apk: URL) async throws -> String { text } }

    /// The native reader first; another tool only when it can't read an APK.
    @Test func fallsBackWhenTheFirstToolFails() async throws {
        let url = URL(fileURLWithPath: "/tmp/x.apk")
        #expect(try await FallbackBadging(primary: Broken(), fallback: Fixed(text: "B")).badging(apk: url) == "B")
        #expect(try await FallbackBadging(primary: Fixed(text: "A"), fallback: Fixed(text: "B")).badging(apk: url) == "A")
        #expect(try await FallbackBadging(primary: Fixed(text: "A"), fallback: nil).badging(apk: url) == "A")
        await #expect(throws: ADBError.self) { try await FallbackBadging(primary: Broken(), fallback: nil).badging(apk: url) }
    }

    @Test func quotesAreEscapedLikeAapt() {
        let text = NativeBadging.format(label: "Bob's TV", icon: "res/a.png", banner: nil)
        #expect(Badging.parse(text) == Badging(label: "Bob's TV", icon: "res/a.png", banner: nil))
    }

    /// The AppArtLoader path: a stand-in APK on disk holding just the two files.
    @Test func readsAStandInApk() async throws {
        let p = Self.parts("home")
        let url = FileManager.default.temporaryDirectory.appending(path: "ember-badging-\(UUID().uuidString).apk")
        defer { try? FileManager.default.removeItem(at: url) }
        try ZipWriter.writeStored(["AndroidManifest.xml": p.manifest, "resources.arsc": p.arsc], to: url)
        #expect(Badging.parse(try await NativeBadging().badging(apk: url)).label == "Ember Home")
    }

    #if os(macOS)
    /// Opt-in: EMBER_APK_DIR=<folder of real APKs> compares this reader with
    /// aapt on each one (third-party APKs never go in the repo).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["EMBER_APK_DIR"] != nil))
    func matchesAaptOnRealApks() async throws {
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["EMBER_APK_DIR"]!)
        let apks = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "apk" }
        #expect(!apks.isEmpty)
        for apk in apks {
            let name = apk.lastPathComponent
            let want = Badging.parse(try await AaptBadgingTool().badging(apk: apk))
            let got = Badging.parse(try await NativeBadging().badging(apk: apk))
            #expect(got.label == want.label, "\(name) label: got \(got.label ?? "nil") want \(want.label ?? "nil")")
            let parts = try await Self.manifestAndTable(apk)
            for (attr, picked, kind) in [(AXML.iconAttr, got.icon, "icon"), (AXML.bannerAttr, got.banner, "banner")] {
                let bitmaps = try Self.bitmapPaths(parts, attr)
                if !bitmaps.isEmpty {
                    #expect(picked.map { bitmaps.contains($0) } == true, "\(name) \(kind): got \(picked ?? "nil"), bitmaps \(bitmaps)")
                }
            }
        }
    }

    static func manifestAndTable(_ apk: URL) async throws -> (manifest: Data, arsc: Data) {
        let zip = ZipReader(reader: LocalFileReader(), path: apk.path)
        let e = try await zip.entries()
        return (try await zip.extract(e.first { $0.name == "AndroidManifest.xml" }!),
                try await zip.extract(e.first { $0.name == "resources.arsc" }!))
    }

    /// Every bitmap file an application attribute resolves to, across configurations.
    static func bitmapPaths(_ p: (manifest: Data, arsc: Data), _ attr: UInt32) throws -> Set<String> {
        guard case .reference(let id) = try AXML(p.manifest).applicationAttribute(attr) else { return [] }
        let table = try ARSC(p.arsc)
        var out = Set<String>()
        for e in table.values(for: id) {
            if case .string(let s) = e.value, ArtPicker.isBitmap(s) { out.insert(s) }
        }
        return out
    }
    #endif
}
