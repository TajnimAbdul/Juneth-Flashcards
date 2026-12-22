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
}
