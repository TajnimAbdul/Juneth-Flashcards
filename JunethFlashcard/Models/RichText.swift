import Foundation

/// How words inside a line are set.
nonisolated struct InlineStyles: OptionSet, Hashable, Sendable {
    let rawValue: Int

    static let bold = InlineStyles(rawValue: 1)
    static let italic = InlineStyles(rawValue: 2)
    static let code = InlineStyles(rawValue: 4)
    /// An equation, whose text is its LaTeX. It has no other styles.
    static let equation = InlineStyles(rawValue: 64)

    // Only for showing what changed between two versions of a card. They're never saved.
    static let washed = InlineStyles(rawValue: 8)
    static let underlined = InlineStyles(rawValue: 16)
    static let removed = InlineStyles(rawValue: 32)

    fileprivate static let names: [(name: String, style: InlineStyles)] = [("bold", .bold), ("italic", .italic), ("code", .code), ("equation", .equation)]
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

/// Text with styles on some of its words. Places in it are counted in UTF-16 units, as text views count them, with each
/// equation as one.
nonisolated struct RichText: Codable, Hashable, Sendable {
    struct Run: Codable, Hashable, Sendable {
        var text: String
        var styles: InlineStyles = []

        var isEquation: Bool { styles.contains(.equation) }
        /// How many places it takes up.
        var length: Int { isEquation ? 1 : text.utf16.count }

        static func equation(_ latex: String) -> Run { Run(text: latex, styles: .equation) }
    }

    /// Stands for an equation where each place has to be one letter. It's what text views use for anything that's drawn.
    static let equationMark = "\u{FFFC}"

    /// Never next to one with the same styles, so equal texts compare as equal. Only an equation can be empty, or have
    /// another beside it.
    private(set) var runs: [Run] = []

    init(_ text: String = "", _ styles: InlineStyles = []) { append(Run(text: text, styles: styles)) }

    init(runs: [Run]) { runs.forEach { append($0) } }

    /// With the LaTeX of its equations.
    var string: String { runs.map(\.text).joined() }
    /// With a mark for each equation, so that places in it are the same as here.
    var marked: String { runs.map { $0.isEquation ? Self.equationMark : $0.text }.joined() }
    /// With the LaTeX of its equations between dollar signs, as it's copied.
    var copied: String { runs.map { $0.isEquation ? "$\($0.text)$" : $0.text }.joined() }
    var length: Int { runs.reduce(0) { $0 + $1.length } }
    var hasEquation: Bool { runs.contains(where: \.isEquation) }
    var isEmpty: Bool { runs.isEmpty }
    var isBlank: Bool { runs.allSatisfy { $0.text.allSatisfy(\.isWhitespace) } }

    private mutating func append(_ run: Run) {
        if run.isEquation {
            var run = run
            run.styles.subtract([.bold, .italic, .code])
            return runs.append(run)
        }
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
            let count = run.length
            defer { start += count }
            let part = range.clamped(to: start..<start + count)
            guard !part.isEmpty else { return nil }
            if run.isEquation { return run }
            let from = String.Index(utf16Offset: part.lowerBound - start, in: run.text)
            let to = String.Index(utf16Offset: part.upperBound - start, in: run.text)
            return Run(text: String(run.text[from..<to]), styles: run.styles)
        })
    }

    mutating func replace(_ range: Range<Int>, with text: RichText) {
        self = self[0..<range.lowerBound] + text + self[range.upperBound..<length]
    }

    /// The styles of the letter before a place, which typing there carries on with. After an equation, those from before it.
    func styles(before offset: Int) -> InlineStyles {
        guard let run = self[max(0, offset - 1)..<max(offset, min(1, length))].runs.first else { return [] }
        if run.isEquation { return offset > 1 ? styles(before: offset - 1) : [] }
        return run.styles
    }

    /// The LaTeX of the equation at a place, if there's one.
    func equation(at place: Int) -> String? {
        guard place >= 0, place < length, let run = self[place..<place + 1].runs.first, run.isEquation else { return nil }
        return run.text
    }

    /// Sets a style on a range, or takes it off if all of the range has it.
    mutating func toggle(_ style: InlineStyles, in range: Range<Int>) { set(style, to: !self[range].isAll(style), in: range) }

    /// Whether every word has a style, leaving out equations, which can't.
    func isAll(_ style: InlineStyles) -> Bool { runs.allSatisfy { $0.isEquation || $0.styles.contains(style) } }

    mutating func set(_ style: InlineStyles, to isOn: Bool, in range: Range<Int>) {
        replace(range, with: RichText(runs: self[range].runs.map {
            Run(text: $0.text, styles: isOn ? $0.styles.union(style) : $0.styles.subtracting(style))
        }))
    }
}

// MARK: - Equations in text

nonisolated extension RichText {
    /// Finds the equation that a `$` at the end of some letters closes: where it starts, with its opening `$`.
    ///
    /// In "$5 and $6" or "a$b$" the signs are only signs, and `$$` isn't for an equation inside a line.
    static func equation(closedAt end: Int, in units: [UInt16]) -> Int? {
        let sign = UInt16(UInt8(ascii: "$")), slash = UInt16(UInt8(ascii: "\\"))
        guard end > 1, units[end] == sign, units[end - 1] != slash, !isSpace(units[end - 1]) else { return nil }
        guard let start = (0..<end).last(where: { units[$0] == sign && ($0 == 0 || units[$0 - 1] != slash) }),
              start + 1 < end, !isSpace(units[start + 1]),
              start == 0 || (units[start - 1] != sign && !isWordUnit(units[start - 1])) else { return nil }
        return start
    }

    /// Text from somewhere else, with whatever is between dollar signs as an equation.
    init(readingEquationsIn text: String, _ styles: InlineStyles = []) {
        let units = Array(text.utf16)
        func string(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
        var runs: [Run] = [], done = 0
        for end in units.indices where end > done {
            // A number after it makes it a price.
            if end + 1 < units.count, Self.isDigit(units[end + 1]) || units[end + 1] == units[end] { continue }
            guard let start = Self.equation(closedAt: end, in: units), start >= done else { continue }
            let latex = string(start + 1..<end)
            guard !latex.contains("\n") else { continue }
            runs += [Run(text: string(done..<start), styles: styles), .equation(latex)]
            done = end + 1
        }
        self.init(runs: runs + [Run(text: string(done..<units.count), styles: styles)])
    }

    static func isSpace(_ unit: UInt16) -> Bool { Unicode.Scalar(unit).map(CharacterSet.whitespacesAndNewlines.contains) ?? false }
    static func isWordUnit(_ unit: UInt16) -> Bool { Unicode.Scalar(unit).map(CharacterSet.alphanumerics.contains) ?? true }
    private static func isDigit(_ unit: UInt16) -> Bool { (0x30...0x39).contains(unit) }
}
