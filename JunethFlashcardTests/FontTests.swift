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

    /// Real italics in the weight that was asked for, not slanted uprights. Lines don't move when words are set in them.
    @Test(arguments: Typeface.allCases, [TextStyle.Weight.regular, .semibold, .bold])
    func italicsAreTheirOwnFont(face: Typeface, weight: TextStyle.Weight) {
        var upright = TextStyle.body.face(face)
        upright.weight = weight
        var italic = upright
        italic.isItalic = true
        let fonts = (upright: upright.nsFont, italic: italic.nsFont)
        #expect(fonts.italic.familyName == fonts.upright.familyName && fonts.italic.fontName != fonts.upright.fontName)
        #expect(fonts.italic.fontDescriptor.symbolicTraits.contains(.italic))
        #expect(CTFontGetMatrix(fonts.italic).c == 0)
        #expect(NSFontManager.shared.weight(of: fonts.italic) == NSFontManager.shared.weight(of: fonts.upright))
        #expect(fonts.italic.ascender == fonts.upright.ascender && fonts.italic.descender == fonts.upright.descender)
    }

    /// Even styles that are normally monospaced use the Mac's own font when a card is set to System.
    @Test(arguments: [TextStyle.headline, .body, .mono])
    func systemMatchesTheMacsFont(style: TextStyle) {
        let font = style.face(.system).nsFont
        #expect(font.familyName == NSFont.systemFont(ofSize: style.size).familyName)
        #expect(font.pointSize == style.size)
    }
}
