import Foundation

/// Turns pasted lines into cards. Each line is `Question :: Answer`, tab-separated, or CSV.
nonisolated enum CardImporter {
    static func parse(_ text: String) -> [CardDraft] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map(draft(from:))
    }

    private static func draft(from line: String) -> CardDraft {
        for separator in ["::", "\t"] {
            if let range = line.range(of: separator) {
                return CardDraft(question: clean(line[..<range.lowerBound]), answer: clean(line[range.upperBound...]))
            }
        }
        // Only the first comma outside quotes splits, so answers can contain commas.
        var isQuoted = false
        for index in line.indices {
            if line[index] == "\"" { isQuoted.toggle() }
            if line[index] == ",", !isQuoted {
                return CardDraft(question: clean(line[..<index]), answer: clean(line[line.index(after: index)...]))
            }
        }
        return CardDraft(question: clean(line[...]), answer: "")
    }

    private static func clean(_ field: Substring) -> String {
        let text = field.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") else { return text }
        return text.dropFirst().dropLast().replacingOccurrences(of: "\"\"", with: "\"")
    }
}
