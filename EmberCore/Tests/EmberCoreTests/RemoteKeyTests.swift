import Testing
@testable import EmberCore

@Suite struct RemoteKeyTests {
    @Test func keycodesMatchAndroid() {
        let expected: [RemoteKey: Int] = [
            .up: 19, .down: 20, .left: 21, .right: 22, .select: 23, .back: 4, .home: 3,
            .menu: 82, .playPause: 85, .rewind: 89, .fastForward: 90, .volumeUp: 24,
            .volumeDown: 25, .mute: 164, .sleep: 223, .wake: 224,
            .play: 126, .pause: 127,
        ]
        #expect(Set(RemoteKey.allCases) == Set(expected.keys))
        for (key, code) in expected { #expect(key.keycode == code, "\(key)") }
    }
}
