import SwiftUI

/// The colours of the tutor's panel. On the study screen they're the deck's, as for everything else there.
struct ChatLook {
    let ink: RGB
    let back: RGB
    let muted: Color
    /// Behind the panel's text, over glass.
    let sheet: Color
    let field: Color
    let border: Color
    let hoverLight: Color
    let scheme: ColorScheme

    init(_ palette: StudyPalette) {
        ink = palette.card.font
        back = palette.card.card
        muted = palette.muted
        sheet = palette.menuSheet
        scheme = palette.sheetScheme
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
    var bubble: Color { ink.color(0.09) }

    // Solid, as they're drawn outside SwiftUI.
    var codeBack: RGB { back.mixed(with: ink, 0.07) }
    var line: RGB { back.mixed(with: ink, 0.18) }
    var faded: RGB { ink.mixed(with: back, 0.4) }
    var link: RGB { scheme == .dark ? RGB(0x8AB4FF) : RGB(0x1F5FD1) }
}

extension ChatLook: Equatable {
    static func == (left: ChatLook, right: ChatLook) -> Bool { left.ink == right.ink && left.back == right.back && left.scheme == right.scheme }
}
