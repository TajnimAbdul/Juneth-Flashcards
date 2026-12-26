import SwiftUI

/// Colour tokens from the "Vellum" design system. Each adapts to light and dark.
extension Color {
    static let ink = Color(light: 0x191B23, dark: 0xF2F2F7)
    static let inkMuted = Color(light: 0x5B5E6D, dark: 0xA1A1AA)
    static let onInk = Color(light: 0xFFFFFF, dark: 0x1C1C1E)

    static let canvas = Color(light: 0xFAF8FF, dark: 0x141416)
    static let surfaceCard = Color(light: 0xFFFFFF, dark: 0x1C1C1E)
    static let surfaceLow = Color(light: 0xF3F3F5, dark: 0x262629)
    static let surfaceMid = Color(light: 0xECECEF, dark: 0x2C2C30)

    /// Takes the place of a painting in a deck that has none. The colour of a card nobody has styled, as pure black is
    /// hard on the eyes.
    static let plainBackdrop = surfaceCard
    /// Laid over a painting on the study screen, but not over a plain backdrop.
    static let paintingScrim = Color.black.opacity(0.15)

    /// Tints the glass that a card is dropped on to delete it.
    static let trash = RGB(0xE5342B).color()

    /// Tint the clear glass that says how a card was rated. Orange is the most vivid, as it turns beige over blue.
    static let again = RGB(0xD5302A).color()
    static let hard = RGB(0xFF7200).color()
    static let good = RGB(0x1F8A4C).color()
    static let easy = RGB(0x2A6FD6).color()

    static let hairline = Color(light: 0xDFDFE3, dark: 0x36363A)
    static let outline = Color(light: 0xC7C8CE, dark: 0x4B4B52)

    /// Washed over a button under the pointer: brightens a dark button, and shades a light one.
    static let hoverLight = Color(light: 0x000000, lightOpacity: 0.07, dark: 0xFFFFFF, darkOpacity: 0.16)

    static let homeFrost = Color(light: 0xF3F3F5, lightOpacity: 0.70, dark: 0x141416, darkOpacity: 0.75)
    static let ambientShadow = Color(light: 0x191B23, dark: 0x000000)

    init(light: UInt32, lightOpacity: Double = 1, dark: UInt32, darkOpacity: Double = 1) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return RGB(isDark ? dark : light).nsColor.withAlphaComponent(isDark ? darkOpacity : lightOpacity)
        })
    }
}

nonisolated enum Spacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let card: CGFloat = 36
    static let panel: CGFloat = 20
}

enum Radius {
    static let field: CGFloat = 12
    static let tile: CGFloat = 16
    static let card: CGFloat = 22
}

enum Motion {
    /// The settle curve shared by hovers, flips and reveals.
    static func settle(_ duration: Double) -> Animation { .timingCurve(0.22, 1, 0.36, 1, duration: duration) }
    static let state = Animation.easeOut(duration: 0.12)
    static let hover = settle(0.36)
    static let queue = settle(0.34)
    static let dissolve = Animation.timingCurve(0.215, 0.61, 0.355, 1, duration: 0.65)

    static func flip(reduced: Bool) -> Animation { settle(reduced ? 0.18 : 0.62) }
    static func rise(reduced: Bool) -> Animation { reduced ? settle(0.18) : .spring(duration: 0.7, bounce: 0.18) }
    static func reveal(reduced: Bool) -> Animation { settle(reduced ? 0.18 : 0.68) }
    static func bin(reduced: Bool) -> Animation { .easeIn(duration: reduced ? 0.18 : 0.3) }
    static func leave(reduced: Bool) -> Animation { .easeIn(duration: reduced ? 0.18 : 0.45) }
    static func throwDuration(reduced: Bool) -> Double { reduced ? 0.18 : 0.75 }
}

extension View {
    /// The diffuse shadow under large floating cards.
    func floatingShadow(strong: Bool = true, dark: Bool) -> some View {
        // Flattened first, so the card casts one shadow rather than one per element.
        compositingGroup().shadow(
            color: .ambientShadow.opacity(strong ? (dark ? 0.50 : 0.17) : (dark ? 0.32 : 0.08)),
            radius: strong ? 20 : 8,
            y: strong ? 16 : 6
        )
    }
}
