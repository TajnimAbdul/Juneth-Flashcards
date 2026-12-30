import Foundation

/// One line or chunk of a card's side.
nonisolated struct Block: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case title, subtitle, heading, strong, body, bullet, code
        /// Its text is LaTeX, which is drawn in the middle of the page.
        case equation
        /// A line across the page.
        case separator
        /// An image.
        case image
        /// A YouTube video.
        case video

        var isHeading: Bool {
            switch self {
            case .title, .subtitle, .heading, .strong: true
            case .body, .bullet, .code, .equation, .separator, .image, .video: false
            }
        }

        /// Whether a block of this kind turns into the title when it's put at the top.
        var canBeTitle: Bool { !isSource && hasText }

        /// Its text is for a computer to read, so it's kept just as it's typed: no styles, shortcuts or corrections.
        var isSource: Bool { self == .code || self == .equation }

        /// One without any has nowhere for the caret to go, so it's selected whole instead.
        var hasText: Bool { self != .separator && !isMedia }

        var isMedia: Bool { self == .image || self == .video }
    }

    /// Goes on top of any text, without changing how the text itself is set.
    enum Decoration: String, Codable, Sendable {
        /// A bar beside the text.
        case focus
        /// A filled box around the text.
        case block
    }

    /// How much a separator stands out.
    enum Weight: String, Codable, CaseIterable, Sendable {
        /// Three dots in the middle.
        case extraLight
        /// A dotted line.
        case light
        case regular
        case heavy
    }

    /// How far bullets can be indented, counting from zero.
    static let deepestLevel = 2

    var id = UUID()
    var kind: Kind
    var text = RichText()
    /// How far a bullet is indented.
    var level = 0
    var decoration: Decoration?
    /// Only for a separator.
    var weight: Weight?
    /// Only for an image.
    var picture: Picture?
    /// Only for a video.
    var video: Video?

    static func separator(_ weight: Weight) -> Block {
        var block = Block(.separator)
        block.weight = weight
        return block
    }

    static func image(_ picture: Picture) -> Block {
        var block = Block(.image)
        block.picture = picture
        return block
    }

    static func video(_ video: Video) -> Block {
        var block = Block(.video)
        block.video = video
        return block
    }

    /// Whether there's nothing on it to see.
    var isBlank: Bool { kind.hasText && text.isBlank }

    /// Only its bar or box stays as it was.
    mutating func makeTitle() {
        kind = .title
        level = 0
    }

    init(_ kind: Kind, _ text: RichText = RichText(), decoration: Decoration? = nil) {
        self.kind = kind
        self.text = text
        self.decoration = decoration
    }

    init(_ kind: Kind, _ text: String, decoration: Decoration? = nil) {
        self.init(kind, RichText(text), decoration: decoration)
    }
}

nonisolated extension [Block] {
    /// As they're copied into other apps.
    var copied: String {
        map { block in
            switch block.kind {
            case .bullet: String(repeating: "\t", count: block.level) + "- " + block.text.copied
            case .equation: "$$\(block.text.string)$$"
            case .separator: "---"
            case .video: block.video?.link.absoluteString ?? ""
            default: block.text.copied
            }
        }
        .joined(separator: "\n")
    }

    var isBlank: Bool { allSatisfy(\.isBlank) }

    /// The first thing written on it, with its equations. `nil` if there are no words.
    var firstLine: RichText? { firstLines(1).first }

    func firstLines(_ most: Int) -> [RichText] {
        lazy.filter { !$0.text.isBlank }.prefix(most).map { $0.kind == .equation ? RichText(runs: [.equation($0.text.string)]) : $0.text }
    }

    /// Without the blank lines at either end, apart from an empty title with something under it.
    var trimmed: [Block] {
        guard let first = firstIndex(where: { !$0.isBlank }),
              let last = lastIndex(where: { !$0.isBlank }) else { return [] }
        return Array(self[(self[0].kind == .title ? 0 : first)...last])
    }

    /// With a title at the top, and no other.
    var titled: [Block] {
        var blocks = self
        if blocks.first?.kind.canBeTitle == true { blocks[0].makeTitle() } else { blocks.insert(Block(.title), at: 0) }
        for index in blocks.indices.dropFirst() where blocks[index].kind == .title { blocks[index].kind = .subtitle }
        return blocks
    }
}
