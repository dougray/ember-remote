/// The parts of `aapt dump badging` Ember uses.
public struct Badging: Equatable, Sendable {
    public var label: String?
    public var icon: String?
    public var banner: String?

    public init(label: String? = nil, icon: String? = nil, banner: String? = nil) {
        self.label = label
        self.icon = icon
        self.banner = banner
    }

    public static func parse(_ text: String) -> Badging {
        var b = Badging()
        for line in text.split(whereSeparator: \.isNewline).map(String.init) {
            if line.hasPrefix("application-label:") {
                b.label = quoted(line.dropFirst("application-label:".count))
            } else if line.hasPrefix("application:") {
                let fields = keyValues(line.dropFirst("application:".count))
                b.label = b.label ?? fields["label"]
                b.icon = fields["icon"]
                b.banner = fields["banner"]
            }
        }
        if b.label?.isEmpty == true { b.label = nil }
        return b
    }

    /// The first '…' value, with \' unescaped.
    private static func quoted(_ s: Substring) -> String? {
        keyValues("x=" + s)["x"]
    }

    private static func keyValues(_ s: Substring) -> [String: String] {
        var result: [String: String] = [:]
        var i = s.startIndex
        while let eq = s[i...].range(of: "='") {
            let key = s[i..<eq.lowerBound].split(separator: " ").last.map(String.init) ?? ""
            var value = ""
            var j = eq.upperBound
            while j < s.endIndex, s[j] != "'" {
                if s[j] == "\\", s.index(after: j) < s.endIndex {
                    j = s.index(after: j)
                }
                value.append(s[j])
                j = s.index(after: j)
            }
            result[key] = value
            guard j < s.endIndex else { break }
            i = s.index(after: j)
        }
        return result
    }
}

public struct ArtChoice: Equatable, Sendable {
    public let path: String
    /// TV banners are 16:9; icons are square.
    public let isBanner: Bool
}

/// Picks the picture to show for an app: its TV banner if it has a bitmap
/// one, otherwise the sharpest bitmap of its launcher icon. Adaptive icons
/// are XML, so their bitmap siblings in other densities are used instead.
public enum ArtPicker {
    static let bitmap = [".png", ".webp"]
    static let densities = ["ldpi": 1, "mdpi": 2, "tvdpi": 3, "hdpi": 4, "xhdpi": 5, "xxhdpi": 6, "xxxhdpi": 7]

    public static func pick(_ b: Badging, entries: [String]) -> ArtChoice? {
        if let banner = b.banner, isBitmap(banner), entries.contains(banner) {
            return ArtChoice(path: banner, isBanner: true)
        }
        guard let icon = b.icon else { return nil }
        let base = baseName(icon)
        let candidates = entries.filter { isBitmap($0) && baseName($0) == base && $0.hasPrefix("res/") }
        if let best = candidates.max(by: { density($0) < density($1) }) {
            return ArtChoice(path: best, isBanner: false)
        }
        return isBitmap(icon) && entries.contains(icon) ? ArtChoice(path: icon, isBanner: false) : nil
    }

    static func isBitmap(_ p: String) -> Bool { bitmap.contains { p.lowercased().hasSuffix($0) } }

    static func baseName(_ p: String) -> String {
        let file = p.split(separator: "/").last.map(String.init) ?? p
        return file.split(separator: ".").first.map(String.init) ?? file
    }

    static func density(_ p: String) -> Int {
        let dir = p.split(separator: "/").dropLast().last.map(String.init) ?? ""
        let qualifiers = dir.split(separator: "-").map(String.init)
        return qualifiers.compactMap { densities[$0] }.max() ?? 0
    }
}
