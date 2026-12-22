import AppKit
import Testing
@testable import JunethFlashcard

/// A font that fails to load falls back silently, so check the design's own faces are in use.
@MainActor
struct FontTests {
    @Test(arguments: [(Typeface.serif, "Gelasio"), (.sans, "Lato"), (.mono, "Spline Sans Mono")])
    func designFontsAreBundled(face: Typeface, family: String) {
        #expect(TextStyle.headline.face(face).nsFont.familyName == family)
    }

    @Test(arguments: [Typeface.serif, .sans, .mono])
    func weightsAreDistinct(face: Typeface) {
        var bold = TextStyle.body.face(face)
        bold.weight = .bold
        #expect(TextStyle.body.face(face).nsFont.fontName != bold.nsFont.fontName)
    }

    /// Even styles that are normally monospaced use the Mac's own font when a card is set to System.
    @Test(arguments: [TextStyle.headline, .body, .mono])
    func systemMatchesTheMacsFont(style: TextStyle) {
        let font = style.face(.system).nsFont
        #expect(font.familyName == NSFont.systemFont(ofSize: style.size).familyName)
        #expect(font.pointSize == style.size)
    }
}
