import SwiftUI

/// Every size, gap and movement of the card editor, apart from the `/` menu's, which are settled. The defaults are the ones in `docs/card-editor-spec.md`.
nonisolated struct PageTuning: Codable, Hashable, Sendable {
    struct Text: Codable, Hashable, Sendable {
        var size: Double
        var lineHeight: Double
        var above: Double
        var below: Double
    }

    var title = Text(size: 26, lineHeight: 34, above: 42, below: 23)
    var subtitle = Text(size: 21, lineHeight: 29, above: 38, below: 16)
    var heading = Text(size: 18, lineHeight: 26, above: 32, below: 14)
    var strong = Text(size: 16, lineHeight: 24, above: 22, below: 12)
    var body = Text(size: 16, lineHeight: 24, above: 16, below: 16)
    var bullet = Text(size: 16, lineHeight: 24, above: 8, below: 8)
    var code = Text(size: 14, lineHeight: 22, above: 18, below: 18)

    var bulletIndent = 27.0
    var bulletDot = 6.0
    var focusWidth = 4.0
    var focusGap = 12.0
    /// How far the bar runs past the text.
    var focusReach = 3.0
    var blockSides = 14.0
    var blockEnds = 12.0
    var codePadding = 16.0
    /// Above and below a separator.
    var separatorSpace = 24.0
    /// Above and below an image or a video.
    var mediaSpace = 18.0
    /// How much darker than the card the block with the caret in it is.
    var caretShade = 0.06

    var springDuration = 0.2
    var springBounce = 0.0
    /// How long the caret takes to follow a letter. The letter itself is never delayed.
    var caretGlide = 0.15
    /// Stretches every movement, to look at it closely.
    var slowMotion = 1.0

    static func keyPath(_ kind: Block.Kind) -> WritableKeyPath<PageTuning, Text> {
        switch kind {
        case .title: \.title
        case .subtitle: \.subtitle
        case .heading: \.heading
        case .strong: \.strong
        // The others have no text to set.
        case .body, .separator, .image, .video: \.body
        case .bullet: \.bullet
        case .code: \.code
        }
    }

    subscript(kind: Block.Kind) -> Text { self[keyPath: Self.keyPath(kind)] }

    var spring: Animation { .spring(duration: springDuration * slowMotion, bounce: springBounce) }

    func style(_ kind: Block.Kind, _ face: Typeface) -> TextStyle {
        let text = self[kind]
        let (weight, tracking): (TextStyle.Weight, CGFloat) = switch kind {
        case .title: (.bold, -0.3)
        case .subtitle: (.bold, -0.2)
        case .heading: (.semibold, -0.1)
        case .strong: (.semibold, 0)
        case .body, .bullet, .code, .separator, .image, .video: (.regular, 0)
        }
        return TextStyle(
            face: kind == .code ? .mono : face,
            size: text.size, weight: weight, lineHeight: text.lineHeight, tracking: tracking
        )
    }
}

nonisolated extension PageTuning {
    /// Reads saved values over the defaults, so one that's new since they were saved doesn't lose the rest.
    init?(saved: Data) {
        guard let defaults = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(PageTuning())) as? [String: Any],
              let values = try? JSONSerialization.jsonObject(with: saved) as? [String: Any],
              let merged = try? JSONSerialization.data(withJSONObject: defaults.merging(values) { $1 }),
              let tuning = try? JSONDecoder().decode(PageTuning.self, from: merged) else { return nil }
        self = tuning
    }
}

/// The learner's tuning, kept in the user defaults.
@Observable
final class Tuning {
    static let shared = Tuning()

    /// A new name, as every value was saved under the old one, `pageTuning`, and would hide the roomier defaults.
    private static let key = "roomyPageTuning"

    var values: PageTuning {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(values), forKey: Self.key) }
    }

    private init() {
        let saved = UserDefaults.standard.data(forKey: Self.key)
        values = saved.flatMap(PageTuning.init(saved:)) ?? PageTuning()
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

    init(_ blocks: [Block], _ tuning: PageTuning) {
        for (index, block) in blocks.enumerated() {
            var place = Place()
            let last = index > 0 ? blocks[index - 1] : nil
            if let last { place.above = Self.gap(last, block, tuning) }
            let joins = last?.decoration == block.decoration
            if last?.decoration == .block, !joins { place.above += tuning.blockEnds }
            switch block.decoration {
            case .focus: place.leading = tuning.focusWidth + tuning.focusGap
            case .block:
                place.leading = tuning.blockSides
                place.trailing = tuning.blockSides
                if !joins { place.above += tuning.blockEnds }
            case nil: break
            }
            if block.kind == .bullet { place.leading += tuning.bulletIndent * Double(block.level + 1) }
            places.append(place)

            if let decoration = block.decoration {
                if joins, let group = groups.last {
                    groups[groups.count - 1].blocks = group.blocks.lowerBound..<index + 1
                } else {
                    groups.append(Group(id: .init(decoration: decoration, first: block.id), blocks: index..<index + 1))
                }
            }
        }
        if blocks.last?.decoration == .block { below = tuning.blockEnds }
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
    private static func gap(_ upper: Block, _ lower: Block, _ tuning: PageTuning) -> CGFloat {
        if upper.kind == .separator || lower.kind == .separator { return tuning.separatorSpace }
        if upper.kind.isMedia || lower.kind.isMedia {
            // A heading below still keeps to what it's the heading of.
            return max(tuning.mediaSpace, lower.kind.isHeading ? tuning[lower.kind].above : 0)
        }
        if upper.kind.isHeading { return tuning[upper.kind].below }
        if lower.kind.isHeading { return tuning[lower.kind].above }
        return max(tuning[upper.kind].below, tuning[lower.kind].above)
    }
}
