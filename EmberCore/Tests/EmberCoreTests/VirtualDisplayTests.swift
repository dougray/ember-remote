import CoreGraphics
import Foundation
import Testing
@testable import EmberCore

func onlineDisplays() -> [CGDirectDisplayID] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    CGGetOnlineDisplayList(32, &ids, &count)
    return Array(ids.prefix(Int(count)))
}

func waitUntil(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return condition()
}

/// Creates a real display. macOS 27 then asks the person at the Mac what to
/// show on it, so these need someone to answer: opt-in, attended only.
///   EMBER_DISPLAY_TESTS=1 swift test --filter VirtualDisplay
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["EMBER_DISPLAY_TESTS"] != nil))
struct VirtualDisplayTests {
    @Test func appearsWhenChosenThenDisappears() async throws {
        let d = try VirtualDisplay(name: "Ember Test", width: 1920, height: 1080)
        print("Answer the macOS prompt for “Ember Test” (Extended Display).")
        let a = await d.waitForArrangement(timeout: 60)
        #expect(a != .waitingForChoice)
        #expect(CGDisplayPixelsWide(d.displayID) == 1920)
        let id = d.displayID
        d.invalidate()
        #expect(await waitUntil(3) { !onlineDisplays().contains(id) })
    }
}
