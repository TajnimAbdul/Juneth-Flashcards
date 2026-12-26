import Foundation

/// How words inside a line are set.
nonisolated struct InlineStyles: OptionSet, Hashable, Sendable {
    let rawValue: Int

    static let bold = InlineStyles(rawValue: 1)
    static let italic = InlineStyles(rawValue: 2)
    static let code = InlineStyles(rawValue: 4)

    // Only for showing what changed between two versions of a card. They're never saved.
    static let washed = InlineStyles(rawValue: 8)
    static let underlined = InlineStyles(rawValue: 16)
    static let removed = InlineStyles(rawValue: 32)

    fileprivate static let names: [(name: String, style: InlineStyles)] = [("bold", .bold), ("italic", .italic), ("code", .code)]
}

nonisolated extension InlineStyles {
    var savedNames: [String] { Self.names.filter { contains($0.style) }.map(\.name) }

    init?(savedName: String) {
        guard let match = Self.names.first(where: { $0.name == savedName }) else { return nil }
        self = match.style
    }
}

/// Stored by name so the library file stays readable.
nonisolated extension InlineStyles: Codable {
    init(from decoder: Decoder) throws {
        let saved = try decoder.singleValueContainer().decode([String].self)
        self = InlineStyles(Self.names.filter { saved.contains($0.name) }.map(\.style))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(savedNames)
    }
}

/// Text with styles on some of its words. Places in it are counted in UTF-16 units, as text views count them.
nonisolated struct RichText: Codable, Hashable, Sendable {
    struct Run: Codable, Hashable, Sendable {
        var text: String
        var styles: InlineStyles = []
    }

    /// Never empty, and never next to one with the same styles, so equal texts compare as equal.
    private(set) var runs: [Run] = []

    init(_ text: String = "", _ styles: InlineStyles = []) { append(Run(text: text, styles: styles)) }

    init(runs: [Run]) { runs.forEach { append($0) } }

    var string: String { runs.map(\.text).joined() }
    var length: Int { runs.reduce(0) { $0 + $1.text.utf16.count } }
    var isEmpty: Bool { runs.isEmpty }
    var isBlank: Bool { runs.allSatisfy { $0.text.allSatisfy(\.isWhitespace) } }

    private mutating func append(_ run: Run) {
        guard !run.text.isEmpty else { return }
        if runs.last?.styles == run.styles {
            runs[runs.count - 1].text += run.text
        } else {
            runs.append(run)
        }
    }

    static func + (left: RichText, right: RichText) -> RichText { RichText(runs: left.runs + right.runs) }

    subscript(range: Range<Int>) -> RichText {
        var start = 0
        return RichText(runs: runs.compactMap { run in
            let count = run.text.utf16.count
            defer { start += count }
            let part = range.clamped(to: start..<start + count)
            guard !part.isEmpty else { return nil }
            let from = String.Index(utf16Offset: part.lowerBound - start, in: run.text)
            let to = String.Index(utf16Offset: part.upperBound - start, in: run.text)
            return Run(text: String(run.text[from..<to]), styles: run.styles)
        })
    }

    mutating func replace(_ range: Range<Int>, with text: RichText) {
        self = self[0..<range.lowerBound] + text + self[range.upperBound..<length]
    }

    /// The styles of the letter before a place, which typing there carries on with.
    func styles(before offset: Int) -> InlineStyles {
        self[max(0, offset - 1)..<max(offset, min(1, length))].runs.first?.styles ?? []
    }

    /// Sets a style on a range, or takes it off if all of the range has it.
    mutating func toggle(_ style: InlineStyles, in range: Range<Int>) {
        let part = self[range]
        let isOn = part.runs.allSatisfy { $0.styles.contains(style) }
        replace(range, with: RichText(runs: part.runs.map {
            Run(text: $0.text, styles: isOn ? $0.styles.subtracting(style) : $0.styles.union(style))
        }))
    }
}
