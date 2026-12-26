import Foundation

/// What the `/` menu offers, in the order it's shown.
nonisolated enum EditorCommand: String, CaseIterable, Identifiable, Sendable {
    case title, subtitle, heading, strong, body, bullet, code, equation
    case extraLightSeparator, lightSeparator, separator, heavySeparator
    case focus, block, bold, italic, inlineCode, inlineEquation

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
        case .equation: "Equation block"
        case .extraLightSeparator: "Extra light separator"
        case .lightSeparator: "Light separator"
        case .separator: "Separator"
        case .heavySeparator: "Heavy separator"
        case .focus: "Focus"
        case .block: "Block"
        case .bold: "Bold"
        case .italic: "Italic"
        case .inlineCode: "Inline code"
        case .inlineEquation: "Inline equation"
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
        case .equation: "sum"
        // The menu draws the separator itself instead.
        case .extraLightSeparator, .lightSeparator, .separator, .heavySeparator: "minus"
        case .focus: "text.quote"
        case .block: "rectangle.fill"
        case .bold: "bold"
        case .italic: "italic"
        case .inlineCode: "chevron.left.forwardslash.chevron.right"
        case .inlineEquation: "x.squareroot"
        }
    }

    /// The separator it adds, if any.
    var weight: Block.Weight? {
        switch self {
        case .extraLightSeparator: .extraLight
        case .lightSeparator: .light
        case .separator: .regular
        case .heavySeparator: .heavy
        default: nil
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
        case .equation: ["math", "latex", "tex", "formula"]
        case .extraLightSeparator: ["separator", "divider", "line", "dots"]
        case .lightSeparator: ["separator", "divider", "line", "dotted"]
        case .separator: ["divider", "line", "regular", "rule", "hr"]
        case .heavySeparator: ["separator", "divider", "line", "thick"]
        case .focus: ["quote", "bar"]
        case .block: ["box", "callout", "note"]
        case .bold: []
        case .italic: ["italics", "emphasis"]
        case .inlineCode: ["code", "mono"]
        case .inlineEquation: ["equation", "math", "latex", "tex", "formula"]
        }
    }

    /// The title can't be set in another style, and no other line can be a title.
    ///
    /// - Parameter isStyled: Whether the caret is in bold or italic words. Body ends that, so then the title has it too.
    static func offered(inTitle: Bool, isStyled: Bool = false) -> [EditorCommand] {
        allCases.filter {
            if $0 == .body { return !inTitle || isStyled }
            return inTitle ? ![.title, .subtitle, .heading, .strong, .bullet].contains($0) : $0 != .title
        }
    }

    /// Those that can be used on several blocks at once.
    static let forBlocks: [EditorCommand] = [.subtitle, .heading, .strong, .body, .bullet, .focus, .block, .bold, .italic, .inlineCode]

    /// Commands whose names start with what was typed, then those known by another word that does.
    static func matching(_ query: String, inTitle: Bool, isStyled: Bool = false) -> [EditorCommand] {
        matching(query, among: offered(inTitle: inTitle, isStyled: isStyled))
    }

    static func matching(_ query: String, among offered: [EditorCommand]) -> [EditorCommand] {
        let query = query.lowercased()
        let named = offered.filter { $0.name.lowercased().hasPrefix(query) }
        return named + offered.filter { command in
            !named.contains(command) && command.aliases.contains { $0.hasPrefix(query) }
        }
    }

    func apply(to page: inout Page) {
        switch self {
        case .title: page.setKind(.title)
        case .subtitle: page.setKind(.subtitle)
        case .heading: page.setKind(.heading)
        case .strong: page.setKind(.strong)
        case .body:
            page.setKind(.body)
            page.typePlain()
        case .bullet: page.setKind(.bullet)
        case .code: page.setKind(.code)
        case .equation: page.setKind(.equation)
        case .extraLightSeparator: page.insertSeparator(.extraLight)
        case .lightSeparator: page.insertSeparator(.light)
        case .separator: page.insertSeparator(.regular)
        case .heavySeparator: page.insertSeparator(.heavy)
        case .focus: page.toggle(.focus)
        case .block: page.toggle(.block)
        case .bold: page.toggle(.bold)
        case .italic: page.toggle(.italic)
        case .inlineCode: page.toggle(.code)
        case .inlineEquation: _ = page.insertEquation()
        }
    }
}
