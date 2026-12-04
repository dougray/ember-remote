import Foundation
import Testing
@testable import EmberCore

@Suite struct TextEscaperTests {
    @Test func spacesBecomePercentS() throws {
        #expect(try TextEscaper.escape("hi there") == "hi%sthere")
    }

    /// The escaped text goes through the TV's shell. Running it through
    /// /bin/sh must print exactly the original (spaces as %s).
    @Test(arguments: [
        "Tom's & \"Jerry\"; $5",
        "a|b>c<d(e)f`g`\\h",
        "*?[x]~#!{y}=+,.-_/:@^",
        "plain123",
    ])
    func shellSeesOriginalText(_ original: String) throws {
        let escaped = try TextEscaper.escape(original)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "printf '%s' \(escaped)"]
        let out = Pipe()
        p.standardOutput = out
        try p.run()
        p.waitUntilExit()
        let printed = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(printed == original.replacingOccurrences(of: " ", with: "%s"))
    }

    @Test(arguments: ["🔥", "café", "line\nbreak", "tab\there", "50%sale"])
    func rejectsWhatTheTVCantType(_ s: String) {
        #expect(throws: TextEscapeError.self) { try TextEscaper.escape(s) }
    }

    @Test func namesTheOffendingCharacter() {
        #expect(throws: TextEscapeError.unsupported("🔥")) { try TextEscaper.escape("hot 🔥") }
    }

    @Test func percentAloneIsFine() throws {
        #expect(try TextEscaper.escape("50%") == "50\\%")
    }
}
