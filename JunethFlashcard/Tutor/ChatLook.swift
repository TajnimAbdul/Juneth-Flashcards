import SwiftUI

/// The colours of the tutor's panel. On the study screen they're the deck's, as for everything else there.
struct ChatLook {
    /// For the `/` menu, which is the editor's.
    let palette: StudyPalette
    let ink: RGB
    let back: RGB
    let muted: Color
    /// The panel itself, which is solid, so that nothing behind it gets in the way of reading.
    let sheet: RGB
    /// Washed over the glass that floats above the messages.
    let glass: Color
    let field: Color
    let border: Color
    let hoverLight: Color
    let scheme: ColorScheme

    init(_ palette: StudyPalette) {
        self.palette = palette
        ink = palette.card.font
        back = palette.card.card
        muted = palette.muted
        // As light as the editor's menu.
        sheet = back.mixed(with: ink, palette.card.isLightOnDark ? 0.09 : 0.02)
        scheme = palette.sheetScheme
        glass = (palette.card.isLightOnDark ? sheet.mixed(with: ink, 0.06) : sheet.mixed(with: .white, 0.6)).color(0.45)
        field = ink.color(0.06)
        border = ink.color(0.12)
        hoverLight = palette.hoverLight
    }

    /// The home screen's, which has no colours of its own.
    init(_ scheme: ColorScheme) {
        self.init(StudyPalette(card: CardPalette(CardStyle(), scheme, isPlain: true)))
    }

    var text: Color { ink.color() }
    /// What the learner said.
    var bubble: Color { ink.color(0.07) }

    // Solid, as they're drawn outside SwiftUI.
    var codeBack: RGB { sheet.mixed(with: ink, 0.07) }
    var line: RGB { sheet.mixed(with: ink, 0.18) }
    var faded: RGB { ink.mixed(with: back, 0.4) }
    var link: RGB { scheme == .dark ? RGB(0x8AB4FF) : RGB(0x1F5FD1) }
}

extension ChatLook: Equatable {
    static func == (left: ChatLook, right: ChatLook) -> Bool { left.ink == right.ink && left.back == right.back && left.scheme == right.scheme }
}
