import Foundation

/// What the `/` menu offers, in the order it's shown.
nonisolated enum EditorCommand: String, CaseIterable, Identifiable, Sendable {
    case title, subtitle, heading, strong, body, bullet, code, focus, block, bold, italic, inlineCode

    var id: Self { self }

    var name: String {
        switch self {
        case .title: "Title"
        case .subtitle: "Subtitle"
        case .heading: "Heading"
        case .strong: "Strong"
        case .body: "Body"
        case .bullet: "Bullet"
        case .code: "Code block"
        case .focus: "Focus"
        case .block: "Block"
        case .bold: "Bold"
        case .italic: "Italic"
        case .inlineCode: "Inline code"
        }
    }

    var symbol: String {
        switch self {
        case .title: "textformat.size.larger"
        case .subtitle: "textformat.size"
        case .heading: "textformat.size.smaller"
        case .strong: "textformat"
        case .body: "text.alignleft"
        case .bullet: "list.bullet"
        case .code: "curlybraces.square"
        case .focus: "text.quote"
        case .block: "rectangle.fill"
        case .bold: "bold"
        case .italic: "italic"
        case .inlineCode: "chevron.left.forwardslash.chevron.right"
        }
    }

    /// Other words people try.
    private var aliases: [String] {
        switch self {
        case .title: ["h1"]
        case .subtitle: ["h2"]
        case .heading: ["h3"]
        case .strong: ["h4"]
        case .body: ["text", "paragraph", "plain"]
        case .bullet: ["list", "point"]
        case .code: ["snippet", "pre"]
        case .focus: ["quote", "bar"]
        case .block: ["box", "callout", "note"]
        case .bold: []
        case .italic: ["emphasis"]
        case .inlineCode: ["code", "mono"]
        }
    }

    /// Commands whose names start with what was typed, then those known by another word that does.
    static func matching(_ query: String) -> [EditorCommand] {
        let query = query.lowercased()
        let named = allCases.filter { $0.name.lowercased().hasPrefix(query) }
        return named + allCases.filter { command in
            !named.contains(command) && command.aliases.contains { $0.hasPrefix(query) }
        }
    }

    func apply(to page: inout Page) {
        switch self {
        case .title: page.setKind(.title)
        case .subtitle: page.setKind(.subtitle)
        case .heading: page.setKind(.heading)
        case .strong: page.setKind(.strong)
        case .body: page.setKind(.body)
        case .bullet: page.setKind(.bullet)
        case .code: page.setKind(.code)
        case .focus: page.toggle(.focus)
        case .block: page.toggle(.block)
        case .bold: page.toggle(.bold)
        case .italic: page.toggle(.italic)
        case .inlineCode: page.toggle(.code)
        }
    }
}
