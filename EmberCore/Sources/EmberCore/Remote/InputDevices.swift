/// The TV's input devices, by name, from `getevent -pl`.
enum InputDevices {
    /// Amazon's virtual keyboard: present on every Fire TV, unlike the
    /// Bluetooth remote's own device, which comes and goes as it sleeps.
    static let keyboard = "amzkeyboard"

    static let command = "getevent -pl 2>/dev/null | grep -E '^add device|name:'; true"

    static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var path: String?
        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("add device"), let r = line.range(of: "/dev/input/") {
                path = String(line[r.lowerBound...]).trimmingCharacters(in: .whitespaces)
            } else if let path, let open = line.firstIndex(of: "\""), let close = line.lastIndex(of: "\""), open < close {
                result[String(line[line.index(after: open)..<close])] = path
            }
        }
        return result
    }
}
