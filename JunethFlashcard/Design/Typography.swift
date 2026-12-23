import SwiftUI
import CoreText

/// The typefaces a card can be set in, and the roles they play in the interface.
nonisolated enum Typeface: String, Codable, CaseIterable, Identifiable, Sendable {
    /// `system` is whatever font macOS itself uses, so it follows the learner's Mac.
    case serif, sans, mono, system

    /// What a card is set in until the learner picks something else.
    static let cardDefault = Typeface.serif

    var id: Self { self }

    var label: String {
        switch self {
        case .serif: "Serif"
        case .sans: "Sans"
        case .mono: "Mono"
        case .system: "System"
        }
    }

    /// Families to try in order. When none is installed, the matching system face is used.
    fileprivate var families: [String] {
        switch self {
        case .serif: ["Gelasio", "Georgia"]
        case .sans: ["Lato"]
        case .mono: ["Spline Sans Mono"]
        case .system: []
        }
    }
}

/// A type token from the design system: face, size, weight, line height and tracking.
struct TextStyle: Hashable {
    enum Weight: Int { case regular = 5, medium = 6, semibold = 8, bold = 9 }

    var face: Typeface
    var size: CGFloat
    var weight: Weight
    var lineHeight: CGFloat
    var tracking: CGFloat = 0

    static let display = TextStyle(face: .serif, size: 36, weight: .semibold, lineHeight: 44, tracking: -0.5)
    static let headline = TextStyle(face: .serif, size: 28, weight: .semibold, lineHeight: 38, tracking: -0.3)
    static let answer = TextStyle(face: .sans, size: 22, weight: .bold, lineHeight: 30, tracking: -0.2)
    static let editor = TextStyle(face: .sans, size: 20, weight: .semibold, lineHeight: 28)
    static let titleLarge = TextStyle(face: .sans, size: 18, weight: .bold, lineHeight: 26, tracking: -0.1)
    static let deckTitle = TextStyle(face: .serif, size: 18, weight: .bold, lineHeight: 26, tracking: -0.1)
    static let title = TextStyle(face: .sans, size: 15, weight: .semibold, lineHeight: 22)
    static let bodyLarge = TextStyle(face: .sans, size: 16, weight: .regular, lineHeight: 26)
    static let body = TextStyle(face: .sans, size: 14, weight: .regular, lineHeight: 22)
    static let bodySmall = TextStyle(face: .sans, size: 13, weight: .regular, lineHeight: 19)
    static let labelLarge = TextStyle(face: .sans, size: 14, weight: .semibold, lineHeight: 20, tracking: 0.1)
    static let label = TextStyle(face: .sans, size: 12, weight: .semibold, lineHeight: 16, tracking: 0.2)
    static let labelSmall = TextStyle(face: .sans, size: 12, weight: .semibold, lineHeight: 14, tracking: 0.3)
    static let section = TextStyle(face: .sans, size: 11, weight: .semibold, lineHeight: 14, tracking: 0.6)
    static let code = TextStyle(face: .mono, size: 13, weight: .medium, lineHeight: 20)
    static let monoLarge = TextStyle(face: .mono, size: 14, weight: .medium, lineHeight: 19)
    static let mono = TextStyle(face: .mono, size: 12, weight: .medium, lineHeight: 17)
    static let monoField = TextStyle(face: .mono, size: 11, weight: .medium, lineHeight: 14)
    static let monoTiny = TextStyle(face: .mono, size: 10, weight: .medium, lineHeight: 12)

    /// The same style in another typeface. `nil` keeps the style's own.
    func face(_ face: Typeface?) -> TextStyle {
        guard let face else { return self }
        var copy = self
        copy.face = face
        return copy
    }

    var nsFont: NSFont { FontLibrary.font(for: self) }

    /// What the line height adds to the font's own.
    var extraLeading: CGFloat {
        let font = nsFont
        return max(0, lineHeight - (font.ascender - font.descender + font.leading))
    }
}

/// Finds fonts for text styles. Any font file in the app bundle is registered at launch,
/// so adding one to `Fonts/` is enough to have it picked up.
enum FontLibrary {
    private static var cache: [TextStyle: NSFont] = [:]

    static func registerBundledFonts() {
        let urls = ["ttf", "otf"].flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: nil) ?? [] }
        guard !urls.isEmpty else { return }
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
    }

    static func font(for style: TextStyle) -> NSFont {
        if let cached = cache[style] { return cached }
        let font = style.face.families.lazy.compactMap { family in
            NSFontManager.shared.font(withFamily: family, traits: [], weight: style.weight.rawValue, size: style.size)
        }.first ?? systemFont(for: style)
        cache[style] = font
        return font
    }

    private static func systemFont(for style: TextStyle) -> NSFont {
        let weight: NSFont.Weight = switch style.weight {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
        return style.face == .mono
            ? .monospacedSystemFont(ofSize: style.size, weight: weight)
            : .systemFont(ofSize: style.size, weight: weight)
    }
}

extension View {
    /// Applies a type token, spreading its extra line height evenly above and below each line.
    func textStyle(_ style: TextStyle) -> some View {
        let extra = style.extraLeading
        return self
            .font(Font(style.nsFont))
            .tracking(style.tracking)
            .lineSpacing(extra)
            .padding(.vertical, extra / 2)
    }
}
