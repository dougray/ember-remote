import Testing
@testable import EmberCore

@Suite struct KeyMapTests {
    @Test(arguments: [
        ("upArrow", RemoteKey.up), ("downArrow", .down), ("leftArrow", .left), ("rightArrow", .right),
        ("return", .select), ("escape", .back), ("delete", .back),
        ("h", .home), ("m", .menu), (" ", .playPause), (",", .rewind), (".", .fastForward),
        ("=", .volumeUp), ("+", .volumeUp), ("-", .volumeDown), ("0", .mute),
    ])
    func mapsKeys(_ key: String, _ expected: RemoteKey) {
        #expect(KeyMap.remoteKey(forKeyEquivalent: key, modifiers: []) == expected)
    }

    @Test func uppercaseLettersWork() {
        #expect(KeyMap.remoteKey(forKeyEquivalent: "H", modifiers: ["shift"]) == .home)
    }

    @Test func commandShortcutsPassThrough() {
        #expect(KeyMap.remoteKey(forKeyEquivalent: "h", modifiers: ["command"]) == nil)
        #expect(KeyMap.remoteKey(forKeyEquivalent: "upArrow", modifiers: ["command"]) == nil)
    }

    @Test func unmappedIsNil() {
        #expect(KeyMap.remoteKey(forKeyEquivalent: "q", modifiers: []) == nil)
    }

    @Test func everyBindingIsListedForTheHelpTable() {
        #expect(KeyMap.bindings.count == 16)
    }
}
