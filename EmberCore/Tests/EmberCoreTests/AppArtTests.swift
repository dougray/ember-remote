import Testing
@testable import EmberCore

@Suite struct BadgingTests {
    @Test func parsesLabelBannerAndIcon() {
        let b = Badging.parse(Fixture.text("badging-with-banner.txt"))
        #expect(b.label == "Sky Courier")
        #expect(b.banner == "res/drawable-xhdpi-v4/tv_banner.png")
        #expect(b.icon == "res/mipmap-anydpi-v26/ic_launcher.xml")
    }

    @Test func noBanner() {
        let b = Badging.parse(Fixture.text("badging-no-banner.txt"))
        #expect(b.label == "Example App")
        #expect(b.banner == nil)
        #expect(b.icon == "res/mipmap-xxhdpi-v4/ic_launcher.png")
    }

    @Test func labelWithEscapedQuote() {
        #expect(Badging.parse("application-label:'Tom\\'s Player'\n").label == "Tom's Player")
    }
}

@Suite struct ArtPickerTests {
    let names = [
        "res/mipmap-anydpi-v26/ic_launcher.xml",
        "res/mipmap-mdpi-v4/ic_launcher.png",
        "res/mipmap-xxxhdpi-v4/ic_launcher.webp",
        "res/mipmap-xhdpi-v4/ic_launcher.png",
        "res/drawable-xhdpi-v4/tv_banner.png",
        "res/mipmap-xxxhdpi-v4/ic_launcher_round.png",
    ]

    @Test func prefersBanner() {
        let b = Badging(label: "x", icon: "res/mipmap-anydpi-v26/ic_launcher.xml", banner: "res/drawable-xhdpi-v4/tv_banner.png")
        #expect(ArtPicker.pick(b, entries: names) == ArtChoice(path: "res/drawable-xhdpi-v4/tv_banner.png", isBanner: true))
    }

    @Test func adaptiveIconFallsBackToSharpestBitmap() {
        let b = Badging(label: "x", icon: "res/mipmap-anydpi-v26/ic_launcher.xml", banner: nil)
        #expect(ArtPicker.pick(b, entries: names) == ArtChoice(path: "res/mipmap-xxxhdpi-v4/ic_launcher.webp", isBanner: false))
    }

    @Test func bitmapIconUsedDirectly() {
        let b = Badging(label: "x", icon: "res/mipmap-xhdpi-v4/ic_launcher.png", banner: nil)
        #expect(ArtPicker.pick(b, entries: names)?.path == "res/mipmap-xxxhdpi-v4/ic_launcher.webp")
    }

    @Test func xmlBannerIsSkipped() {
        let b = Badging(label: "x", icon: "res/mipmap-mdpi-v4/ic_launcher.png", banner: "res/drawable/banner.xml")
        #expect(ArtPicker.pick(b, entries: names)?.isBanner == false)
    }

    @Test func nothingUsable() {
        #expect(ArtPicker.pick(Badging(label: "x", icon: "res/a.xml", banner: nil), entries: ["res/a.xml"]) == nil)
    }
}
