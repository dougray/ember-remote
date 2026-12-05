import SwiftUI
import EmberCore

/// The main remote: d-pad, navigation and transport, typing. Arrow keys and
/// the other shortcuts work whenever this view has focus.
struct RemoteView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 22) {
            StatusBanner()
            HStack(spacing: 18) {
                RemoteButton(key: .back, symbol: "arrow.uturn.backward", label: "Back (Esc)")
                RemoteButton(key: .home, symbol: "house.fill", label: "Home (H)")
                RemoteButton(key: .menu, symbol: "line.3.horizontal", label: "Menu (M)")
            }
            DPad()
            HStack(spacing: 18) {
                RemoteButton(key: .rewind, symbol: "backward.fill", label: "Rewind (,)")
                RemoteButton(key: .playPause, symbol: "playpause.fill", label: "Play/Pause (Space)", size: 48)
                RemoteButton(key: .fastForward, symbol: "forward.fill", label: "Fast forward (.)")
            }
            HStack(spacing: 18) {
                RemoteButton(key: .volumeDown, symbol: "speaker.wave.1.fill", label: "Volume down (−)")
                RemoteButton(key: .mute, symbol: "speaker.slash.fill", label: "Mute (0)")
                RemoteButton(key: .volumeUp, symbol: "speaker.wave.3.fill", label: "Volume up (=)")
            }
            TypeTextView()
            HStack {
                Button("Sleep") { model.press(.sleep) }
                Button("Wake") { model.press(.wake) }
                Button("TV settings") { Task { await model.openTVSettings() } }
                    .help("Opens the TV's Settings screen.")
                Spacer()
                Button("Force stop app") { Task { await model.forceStop() } }
                    .help("Force-stops the app in front. Never stops the home screen.")
                Button("Restart app") { Task { await model.relaunch() } }
            }
            .controlSize(.small)
            .tint(Theme.ash)
        }
        .padding(24)
        .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.soot)
        .environment(\.colorScheme, .dark)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(phases: [.down, .repeat]) { press in
            guard let key = KeyMap.remoteKey(forKeyEquivalent: KeyNames.name(press.key, press.characters),
                                             modifiers: KeyNames.modifiers(press.modifiers)) else { return .ignored }
            model.press(key, isRepeat: press.phase == .repeat)
            return .handled
        }
    }
}

/// SwiftUI key presses → the names `KeyMap` uses.
enum KeyNames {
    static func name(_ key: KeyEquivalent, _ characters: String) -> String {
        switch key {
        case .upArrow: "upArrow"
        case .downArrow: "downArrow"
        case .leftArrow: "leftArrow"
        case .rightArrow: "rightArrow"
        case .return: "return"
        case .escape: "escape"
        case .delete, .deleteForward: "delete"
        case .space: " "
        default: characters
        }
    }

    static func modifiers(_ m: EventModifiers) -> Set<String> {
        var s: Set<String> = []
        if m.contains(.command) { s.insert("command") }
        if m.contains(.option) { s.insert("option") }
        if m.contains(.control) { s.insert("control") }
        if m.contains(.shift) { s.insert("shift") }
        return s
    }
}
