import SwiftUI

/// The colours of the tutor's panel. On the study screen they're the deck's, as for everything else there.
struct ChatLook {
    /// For the `/` menu, which is the editor's.
    let palette: StudyPalette
    /// The deck's, for everything in the chat but code.
    let typeface: Typeface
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

    init(_ palette: StudyPalette, _ typeface: Typeface = .cardDefault) {
        (self.palette, self.typeface) = (palette, typeface)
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

    // MARK: Text

    /// What's said, on both sides, is set as on a card.
    var body: TextStyle { PageStyle.style(.body, typeface) }
    /// Tables, which have less room.
    var small: TextStyle { TextStyle(face: typeface, size: 15, weight: .regular, lineHeight: 22) }
    /// A little smaller than on a card, so that a drawing of 46 letters fits in the narrowest panel.
    var code: TextStyle { TextStyle(face: .mono, size: 13, weight: .medium, lineHeight: 20) }
    var equationSize: CGFloat { PageStyle.equationSize }

    func heading(_ level: Int) -> TextStyle {
        var style = PageStyle.style(level <= 2 ? .heading : .strong, typeface)
        if level <= 2 { style.weight = .bold }
        return style
    }

    // Solid, as they're drawn outside SwiftUI.
    var codeBack: RGB { sheet.mixed(with: ink, 0.07) }
    /// The same in the learner's own bubble, which is as dark as that already.
    var saidCodeBack: RGB { sheet.mixed(with: ink, 0.16) }
    var line: RGB { sheet.mixed(with: ink, 0.18) }
    /// The logo in an empty chat: the panel's own colour with a little of the text's, and never a grey.
    var ghost: RGB { sheet.mixed(with: ink, 0.13) }
    var faded: RGB { ink.mixed(with: back, 0.4) }
    var link: RGB { scheme == .dark ? RGB(0x8AB4FF) : RGB(0x1F5FD1) }
}

extension ChatLook: Equatable {
    static func == (left: ChatLook, right: ChatLook) -> Bool { left.ink == right.ink && left.back == right.back && left.typeface == right.typeface && left.scheme == right.scheme }
}
