/// A Fire TV remote button and its Android keycode.
public enum RemoteKey: String, CaseIterable, Sendable {
    case up, down, left, right, select, back, home, menu
    case playPause, play, pause, rewind, fastForward
    case volumeUp, volumeDown, mute
    case sleep, wake

    public var keycode: Int {
        switch self {
        case .up: 19
        case .down: 20
        case .left: 21
        case .right: 22
        case .select: 23
        case .back: 4
        case .home: 3
        case .menu: 82
        case .playPause: 85
        case .play: 126
        case .pause: 127
        case .rewind: 89
        case .fastForward: 90
        case .volumeUp: 24
        case .volumeDown: 25
        case .mute: 164
        case .sleep: 223
        case .wake: 224
        }
    }

    /// Linux input code for the same button, for writing straight to the
    /// TV's virtual keyboard device. Taken from Fire OS's amzkeyboard.kl.
    public var linuxCode: Int {
        switch self {
        case .up: 103
        case .down: 108
        case .left: 105
        case .right: 106
        case .select: 353
        case .back: 158
        case .home: 172
        case .menu: 139
        case .playPause: 164
        case .play: 207
        case .pause: 201
        case .rewind: 168
        case .fastForward: 208
        case .volumeUp: 115
        case .volumeDown: 114
        case .mute: 113
        case .sleep: 142
        case .wake: 143
        }
    }
}
