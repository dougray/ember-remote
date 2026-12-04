public enum TextEscapeError: Error, Equatable, Sendable {
    case unsupported(Character)
}

/// Prepares text for `input text`, which runs through the TV's shell.
/// Every non-alphanumeric character is backslash-escaped so the shell
/// passes it through literally, and spaces become `%s` (input's own space
/// code). Fire OS 7 can only type printable ASCII, so anything else is
/// rejected up front rather than silently dropped.
public enum TextEscaper {
    public static func escape(_ s: String) throws -> String {
        var out = ""
        var previous: Character?
        for c in s {
            guard let ascii = c.asciiValue, (0x20...0x7E).contains(ascii) else {
                throw TextEscapeError.unsupported(c)
            }
            // input turns a literal "%s" into a space; there's no escape for it.
            if c == "s", previous == "%" { throw TextEscapeError.unsupported("%") }
            if c == " " {
                out += "%s"
            } else if c.isLetter || c.isNumber {
                out.append(c)
            } else {
                out += "\\\(c)"
            }
            previous = c
        }
        return out
    }
}
