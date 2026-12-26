import SwiftUI

/// Every size, gap and movement of a card's page, as set out in `docs/card-editor-spec.md`. The `/` menu has its own.
nonisolated enum PageStyle {
    struct Text: Sendable {
        var size: Double
        var lineHeight: Double
        var above: Double
        var below: Double
    }

    static let title = Text(size: 26, lineHeight: 34, above: 42, below: 23)
    static let subtitle = Text(size: 21, lineHeight: 29, above: 38, below: 16)
    static let heading = Text(size: 18, lineHeight: 26, above: 32, below: 14)
    static let strong = Text(size: 16, lineHeight: 24, above: 22, below: 12)
    static let body = Text(size: 16, lineHeight: 24, above: 16, below: 16)
    static let bullet = Text(size: 16, lineHeight: 24, above: 8, below: 8)
    static let code = Text(size: 14, lineHeight: 22, above: 18, below: 18)
    /// The LaTeX of an equation block.
    static let equation = Text(size: 13, lineHeight: 20, above: 18, below: 18)

    static let bulletIndent = 27.0
    static let bulletDot = 6.0
    static let focusWidth = 4.0
    static let focusGap = 12.0
    /// How far the bar runs past the text.
    static let focusReach = 3.0
    static let blockSides = 14.0
    static let blockEnds = 12.0
    static let codePadding = 16.0
    /// How large the equation in an equation block is drawn. The maths font looks smaller than others do.
    static let equationSize = 20.0
    /// Between an equation and the box with its LaTeX.
    static let sourceGap = 12.0
    static let sourceSides = 12.0
    static let sourceEnds = 8.0
    /// Above and below a separator.
    static let separatorSpace = 24.0
    /// Above and below an image or a video.
    static let mediaSpace = 18.0
    /// How much darker than the card the block with the caret in it is.
    static let caretShade = 0.06

    static let springDuration = 0.2
    /// How long the caret takes to follow a letter. The letter itself is never delayed.
    static let caretGlide = 0.15

    static let spring = Animation.spring(duration: springDuration, bounce: 0)

    static func text(_ kind: Block.Kind) -> Text {
        switch kind {
        case .title: title
        case .subtitle: subtitle
        case .heading: heading
        case .strong: strong
        // The others have no text to set.
        case .body, .separator, .image, .video: body
        case .bullet: bullet
        case .code: code
        case .equation: equation
        }
    }

    static func style(_ kind: Block.Kind, _ face: Typeface) -> TextStyle {
        let text = text(kind)
        let (weight, tracking): (TextStyle.Weight, CGFloat) = switch kind {
        case .title: (.bold, -0.3)
        case .subtitle: (.bold, -0.2)
        case .heading: (.semibold, -0.1)
        case .strong: (.semibold, 0)
        case .body, .bullet, .code, .equation, .separator, .image, .video: (.regular, 0)
        }
        return TextStyle(
            face: kind.isSource ? .mono : face,
            size: text.size, weight: weight, lineHeight: text.lineHeight, tracking: tracking
        )
    }
}

/// Where the blocks of a page go: the space between them, and what decorations and bullets add around them.
nonisolated struct PageMetrics {
    struct Place {
        /// The space over the block, including any padding of a box that starts with it.
        var above: CGFloat = 0
        var leading: CGFloat = 0
        var trailing: CGFloat = 0
    }

    /// Neighbouring blocks under one bar or in one box.
    struct Group: Hashable, Identifiable {
        struct ID: Hashable {
            let decoration: Block.Decoration
            let first: Block.ID
        }

        /// Stays the same as lines above it come and go, so the bar or box moves along with its text.
        let id: ID
        var blocks: Range<Int>
    }

    private(set) var places: [Place] = []
    private(set) var groups: [Group] = []
    /// The space under the last block.
    private(set) var below: CGFloat = 0

    init(_ blocks: [Block]) {
        for (index, block) in blocks.enumerated() {
            var place = Place()
            let last = index > 0 ? blocks[index - 1] : nil
            if let last { place.above = Self.gap(last, block) }
            let joins = last?.decoration == block.decoration
            if last?.decoration == .block, !joins { place.above += PageStyle.blockEnds }
            switch block.decoration {
            case .focus: place.leading = PageStyle.focusWidth + PageStyle.focusGap
            case .block:
                place.leading = PageStyle.blockSides
                place.trailing = PageStyle.blockSides
                if !joins { place.above += PageStyle.blockEnds }
            case nil: break
            }
            if block.kind == .bullet { place.leading += PageStyle.bulletIndent * Double(block.level + 1) }
            places.append(place)

            if let decoration = block.decoration {
                if joins, let group = groups.last {
                    groups[groups.count - 1].blocks = group.blocks.lowerBound..<index + 1
                } else {
                    groups.append(Group(id: .init(decoration: decoration, first: block.id), blocks: index..<index + 1))
                }
            }
        }
        if blocks.last?.decoration == .block { below = PageStyle.blockEnds }
    }

    /// The top and bottom of each block down the page, given how tall they are.
    func rows(_ heights: [CGFloat]) -> [ClosedRange<CGFloat>] {
        var y: CGFloat = 0
        return zip(places, heights).map { place, height in
            y += place.above
            defer { y += height }
            return y...y + height
        }
    }

    /// A separator keeps to its own space on both sides, and so does a heading, which holds it close to what it's the heading of.
    private static func gap(_ upper: Block, _ lower: Block) -> CGFloat {
        if upper.kind == .separator || lower.kind == .separator { return PageStyle.separatorSpace }
        if upper.kind.isMedia || lower.kind.isMedia {
            // A heading below still keeps to what it's the heading of.
            return max(PageStyle.mediaSpace, lower.kind.isHeading ? PageStyle.text(lower.kind).above : 0)
        }
        if upper.kind.isHeading { return PageStyle.text(upper.kind).below }
        if lower.kind.isHeading { return PageStyle.text(lower.kind).above }
        return max(PageStyle.text(upper.kind).below, PageStyle.text(lower.kind).above)
    }
}
