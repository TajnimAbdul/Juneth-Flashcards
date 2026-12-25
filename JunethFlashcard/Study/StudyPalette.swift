import SwiftUI

/// Colours for the panels around the stage. A custom card colour tints the whole workspace.
struct StudyPalette {
    let card: CardPalette

    private var isCustom: Bool { card.isCustom }
    private var isDark: Bool { card.isDark }

    private func mix(_ amount: Double, _ opacity: Double) -> Color {
        card.card.mixed(with: card.font, amount).color(opacity)
    }

    var blank: Color { card.canvas.color() }
    var frost: Color {
        if isCustom { return mix(0.05, 0.58) }
        return isDark ? RGB(0x141416).color(0.75) : RGB(0xF3F3F5).color(0.65)
    }

    var text: Color { isCustom ? card.ink : .ink }
    var muted: Color { isCustom ? card.font.mixed(with: card.card, 0.22).color() : .inkMuted }
    /// For buttons that delete. Falls back to the text's colour on a card too close to red to read it against.
    var destructive: Color {
        let red = sheetScheme == .dark ? RGB(0xFF6961) : RGB(0xC62828)
        return abs(red.luminance - card.card.luminance) > 0.25 ? red.color() : text
    }
    var divider: Color { isCustom ? mix(0.14, 0.35) : Color.ink.opacity(0.10) }

    func row(isActive: Bool) -> Color {
        if isCustom {
            if isActive { return mix(0.13, 0.78) }
            return card.card.luminance > 0.45 ? card.card.mixed(with: .white, 0.42).color(0.80) : mix(0.12, 0.76)
        }
        if isDark { return .white.opacity(isActive ? 0.11 : 0.045) }
        return .white.opacity(isActive ? 0.85 : 0.50)
    }

    func rowBorder(isActive: Bool) -> Color {
        if isCustom { return isActive ? mix(0.24, 0.55) : mix(0.14, 0.35) }
        return Color.ink.opacity(isActive ? 0.15 : 0.06)
    }

    func fontButton(isActive: Bool) -> Color {
        if isCustom { return isActive ? mix(0.13, 0.78) : mix(0.05, 0.52) }
        return Color.ink.opacity(isActive ? 0.11 : 0.045)
    }

    func fontButtonBorder(isActive: Bool) -> Color {
        if isCustom { return isActive ? mix(0.24, 0.55) : mix(0.14, 0.35) }
        return isActive ? Color.ink.opacity(0.15) : .clear
    }

    var field: Color { isCustom ? mix(0.05, 0.52) : .white.opacity(isDark ? 0.06 : 0.60) }
    var fieldBorder: Color { isCustom ? mix(0.14, 0.35) : Color.ink.opacity(0.10) }

    /// Tint for the glass controls that float over the stage.
    var control: Color { mix(0.05, isCustom ? 0.58 : 0.45) }
    /// Darkens the part of a glass control whose panel is showing.
    var controlSelected: Color { .black.opacity(sheetScheme == .dark ? 0.35 : 0.14) }
    var hoverLight: Color { card.hoverLight }
    /// A lighter tint for glass large enough to show the painting through it. It's stronger where the glass
    /// goes against the app's appearance, as the canvas behind works against the text there.
    var sheet: Color { mix(0.05, (sheetScheme == .dark) == isDark ? 0.22 : 0.50) }
    /// Frosted glass in the card's own colour, just solid enough to read on. A dark card's is a little lighter.
    var menuSheet: Color { mix(card.isLightOnDark ? 0.09 : 0.02, 0.85) }
    /// Catches the light along the top and bottom of the menu's sheet.
    var menuEdge: LinearGradient {
        let light = Color.white.opacity(card.isLightOnDark ? 0.22 : 0.8), side = Color.white.opacity(card.isLightOnDark ? 0.06 : 0.3)
        return LinearGradient(
            stops: [.init(color: light, location: 0), .init(color: side, location: 0.15),
                    .init(color: side, location: 0.85), .init(color: light, location: 1)],
            startPoint: .top, endPoint: .bottom
        )
    }
    /// Light glass behind dark text and dark glass behind light text. A deck's own colours can call for
    /// the opposite of the app's appearance.
    var sheetScheme: ColorScheme { card.isLightOnDark ? .dark : .light }
}
