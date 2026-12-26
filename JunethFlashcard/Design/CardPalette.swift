import SwiftUI

/// The colours of a deck's cards. Custom card and font colours are mixed to derive
/// borders, badges and inset boxes, so any combination still looks of a piece.
struct CardPalette {
    let card: RGB
    let font: RGB
    let canvas: RGB
    let isCustom: Bool
    let isDark: Bool

    /// - Parameter isPlain: Whether the deck has no painting. Its canvas then matches `Color.plainBackdrop`, which would
    ///   otherwise show as a faint patch while it spreads.
    init(_ style: CardStyle, _ scheme: ColorScheme, isPlain: Bool = false) {
        isDark = scheme == .dark
        let defaults = Self.defaults(scheme)
        card = style.card ?? defaults.card
        font = style.font ?? Self.readableFont(on: card)
        canvas = style.canvas ?? (isPlain ? defaults.card : defaults.canvas)
        isCustom = card != defaults.card
        hasCustomFont = font != defaults.font
    }

    private let hasCustomFont: Bool

    static func defaults(_ scheme: ColorScheme) -> (card: RGB, font: RGB, canvas: RGB) {
        scheme == .dark ? (RGB(0x1C1C1E), RGB(0xF2F2F7), RGB(0x141416)) : (RGB(0xFFFFFF), RGB(0x191B23), RGB(0xFAF8FF))
    }

    /// The light or dark default font, whichever stands out more. A pastel card in dark mode gets dark text.
    private static func readableFont(on card: RGB) -> RGB {
        let light = defaults(.dark).font, dark = defaults(.light).font
        return light.luminance - card.luminance > card.luminance - dark.luminance ? light : dark
    }

    var background: Color { card.color() }
    var ink: Color { font.color() }
    var muted: Color { isCustom || hasCustomFont ? font.mixed(with: card, 0.24).color() : .inkMuted }
    var border: Color { isCustom ? card.mixed(with: font, 0.14).color() : .hairline }
    var inset: Color {
        if isCustom { return card.mixed(with: font, 0.065).color() }
        return isDark ? .white.opacity(0.05) : .surfaceLow
    }
    /// Behind inline code. Solid, as it's drawn outside SwiftUI.
    var pill: RGB { card.mixed(with: font, 0.09) }
    /// Behind words that were added or changed, when an old version of a card is shown.
    var wash: RGB {
        // Blue turns grey over a warm colour.
        let isWarm = card.red - card.blue > 0.08
        return card.mixed(with: isWarm ? RGB(0x2FA35A) : RGB(0x2F80ED), isLightOnDark ? 0.34 : isWarm ? 0.28 : 0.20)
    }
    /// Words that were taken out.
    var faded: RGB { font.mixed(with: card, 0.5) }
    /// A darker shade of the card itself. A card too dark for one gets a lighter shade.
    func shaded(_ shade: Double) -> RGB {
        let brightness = max(card.red, card.green, card.blue)
        guard brightness > Self.darkestShaded else { return card.mixed(with: .white, shade) }
        // Scaling all three keeps the hue.
        let scale = max(0, brightness - shade) / brightness
        return RGB(red: card.red * scale, green: card.green * scale, blue: card.blue * scale)
    }

    private static let darkestShaded = 0.06

    /// `Color.hoverLight` for buttons in the card's colours, which may be the opposite of the app's appearance.
    var hoverLight: Color { font.color(isLightOnDark ? 0.16 : 0.08) }
    /// The New tag has the card's own colours the other way round, a little softer, so it can be read whenever the card can.
    var tag: Color { font.mixed(with: card, 0.12).color() }
    var tagInk: Color { background }
    var isLightOnDark: Bool { font.luminance > card.luminance }
    var badgeInk: Color { isCustom ? ink : muted }
    var badgeBorder: Color { isCustom ? border : .clear }
}
