/// Mac keyboard → remote button. Key names are SwiftUI-style ("upArrow",
/// "return", "escape", "delete") or the typed character.
public enum KeyMap {
    /// In display order, for the shortcuts table.
    public static let bindings: [(key: String, label: String, remote: RemoteKey)] = [
        ("upArrow", "↑", .up), ("downArrow", "↓", .down), ("leftArrow", "←", .left), ("rightArrow", "→", .right),
        ("return", "Return", .select), ("escape", "Esc", .back), ("delete", "Delete", .back),
        ("h", "H", .home), ("m", "M", .menu), (" ", "Space", .playPause),
        (",", ",", .rewind), (".", ".", .fastForward),
        ("=", "=", .volumeUp), ("+", "+", .volumeUp), ("-", "−", .volumeDown), ("0", "0", .mute),
    ]

    /// Nil for unmapped keys and for anything with ⌘, so menu shortcuts
    /// keep working.
    public static func remoteKey(forKeyEquivalent key: String, modifiers: Set<String>) -> RemoteKey? {
        guard !modifiers.contains("command") else { return nil }
        let k = key.count == 1 ? key.lowercased() : key
        return bindings.first { $0.key == k }?.remote
    }
}
