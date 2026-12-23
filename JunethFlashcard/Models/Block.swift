import Foundation

/// One line or chunk of a card's side.
nonisolated struct Block: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case title, subtitle, heading, strong, body, bullet, code

        var isHeading: Bool {
            switch self {
            case .title, .subtitle, .heading, .strong: true
            case .body, .bullet, .code: false
            }
        }
    }

    /// Goes on top of any text, without changing how the text itself is set.
    enum Decoration: String, Codable, Sendable {
        /// A bar beside the text.
        case focus
        /// A filled box around the text.
        case block
    }

    /// How far bullets can be indented, counting from zero.
    static let deepestLevel = 2

    var id = UUID()
    var kind: Kind
    var text = RichText()
    /// How far a bullet is indented.
    var level = 0
    var decoration: Decoration?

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
    var isBlank: Bool { allSatisfy(\.text.isBlank) }

    /// Without the blank lines at either end.
    var trimmed: [Block] {
        guard let first = firstIndex(where: { !$0.text.isBlank }),
              let last = lastIndex(where: { !$0.text.isBlank }) else { return [] }
        return Array(self[first...last])
    }
}
