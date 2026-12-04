import SwiftUI

/// Red on black. Text and highlights are red; surfaces are black, with a
/// faintly red-tinted raised layer for buttons. The Mac keeps the reds the
/// owner approved there; the iPhone (and Watch) use the spec's pure reds,
/// the same ones as Ember Home on the TV.
enum Theme {
    /// Window and remote background.
    static let soot = Color.black
    #if os(macOS)
    /// Buttons and raised surfaces.
    static let sootRaised = Color(red: 0x1C / 255, green: 0x08 / 255, blue: 0x09 / 255)
    /// Highlights, the d-pad ring, the accent colour.
    static let ember = Color(red: 0xE5 / 255, green: 0x1C / 255, blue: 0x23 / 255)
    /// The hot centre of the select button.
    static let core = Color(red: 0xFF / 255, green: 0x5A / 255, blue: 0x4E / 255)
    /// Warnings banner fill.
    static let coal = Color(red: 0x5C / 255, green: 0x08 / 255, blue: 0x0C / 255)
    /// Primary text: bright red, 5.6:1 on black.
    static let ash = Color(red: 0xFF / 255, green: 0x45 / 255, blue: 0x45 / 255)
    /// Secondary text.
    static let ashDim = Color(red: 0xB8 / 255, green: 0x3A / 255, blue: 0x3A / 255)
    #else
    static let sootRaised = Color(red: 0x14 / 255, green: 0, blue: 0)
    /// Focus and highlights: #FF0000.
    static let ember = Color(red: 1, green: 0, blue: 0)
    static let core = Color(red: 1, green: 0, blue: 0)
    static let coal = Color(red: 0x5C / 255, green: 0, blue: 0)
    /// Text: #E00000.
    static let ash = Color(red: 0xE0 / 255, green: 0, blue: 0)
    /// Secondary: #900000.
    static let ashDim = Color(red: 0x90 / 255, green: 0, blue: 0)
    #endif
}
