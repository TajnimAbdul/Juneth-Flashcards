import Foundation

/// Reads the Markdown that the tutor writes, also while it's only half there.
nonisolated enum ChatMarkdown {
    enum Part: Hashable, Sendable {
        case heading(Int, [Span])
        case paragraph([Span])
        /// `mark` is a number with its dot, or `nil` for a bullet.
        case item(level: Int, mark: String?, [Span])
        case quote([Span])
        case code(String)
        case equation(String)
        case table(header: [[Span]], rows: [[[Span]]])
        case rule
    }

    struct Span: Hashable, Sendable {
        enum Kind: Hashable, Sendable { case text, code, equation, link(URL) }

        var text: String
        var kind = Kind.text
        var isBold = false
        var isItalic = false
    }

    // MARK: Lines

    static func parts(of markdown: String) -> [Part] {
        var lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")[...]
        var parts: [Part] = []
        /// Lines of a paragraph that isn't over yet.
        var open: [String] = []
        func close() {
            if !open.isEmpty { parts.append(.paragraph(spans(in: open.joined(separator: "\n")))) }
            open = []
        }

        while let line = lines.popFirst() {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.isEmpty {
                close()
            } else if text.hasPrefix("```") || text.hasPrefix("~~~") {
                close()
                parts.append(.code(code(&lines, fence: String(text.prefix(3)), indent: line.prefix(while: \.isWhitespace).count)))
            } else if let latex = equation(text, &lines) {
                close()
                parts.append(.equation(latex))
            } else if let next = lines.first, isTableRule(next), text.contains("|") {
                close()
                lines.removeFirst()
                parts.append(table(header: text, &lines))
            } else if let heading = text.wholeMatch(of: /(#{1,6})\s+(.+?)\s*#*/) {
                close()
                parts.append(.heading(heading.1.count, spans(in: String(heading.2))))
            } else if text.wholeMatch(of: /(-\s*){3,}|(\*\s*){3,}|(_\s*){3,}/) != nil {
                close()
                parts.append(.rule)
            } else if text.hasPrefix(">") {
                close()
                var quoted = [text]
                while let next = lines.first?.trimmingCharacters(in: .whitespaces), next.hasPrefix(">") {
                    quoted.append(next)
                    lines.removeFirst()
                }
                parts.append(.quote(spans(in: quoted.map { $0.dropFirst().trimmingCharacters(in: .whitespaces) }.joined(separator: "\n"))))
            } else if let item = text.wholeMatch(of: /(?:[-*+•]|(\d{1,3})[.)])\s+(.+)/) {
                close()
                var said = [String(item.2)]
                // Goes on for as long as it's indented.
                while let next = lines.first, next.hasPrefix("  "), isPlain(next.trimmingCharacters(in: .whitespaces)) {
                    said.append(next.trimmingCharacters(in: .whitespaces))
                    lines.removeFirst()
                }
                parts.append(.item(level: level(of: line), mark: item.1.map { "\($0)." }, spans(in: said.joined(separator: "\n"))))
            } else {
                open.append(text)
            }
        }
        close()
        return parts
    }

    /// Reads what the learner wrote, where only code and equations stand for something else. The rest stays as they typed it.
    static func saidParts(of text: String) -> [Part] {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")[...]
        var parts: [Part] = []
        var open: [String] = []
        func close() {
            let said = open.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !said.isEmpty { parts.append(.paragraph(spans(in: said, isSaid: true))) }
            open = []
        }
        while let line = lines.popFirst() {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("```") || text.hasPrefix("~~~"), !text.dropFirst(3).contains(text.prefix(1)) {
                close()
                parts.append(.code(code(&lines, fence: String(text.prefix(3)), indent: line.prefix(while: \.isWhitespace).count)))
            } else if let latex = equation(text, &lines) {
                close()
                parts.append(.equation(latex))
            } else {
                open.append(line)
            }
        }
        close()
        return parts
    }

    private static func level(of line: String) -> Int {
        let indent = line.prefix(while: \.isWhitespace).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        return min(3, indent < 2 ? 0 : indent < 5 ? 1 : indent < 8 ? 2 : 3)
    }

    private static func isPlain(_ text: String) -> Bool {
        !text.isEmpty && !text.hasPrefix("```") && !text.hasPrefix("$$") && !text.hasPrefix("\\[") && !text.hasPrefix("|")
            && text.wholeMatch(of: /(?:[-*+•]|\d{1,3}[.)])\s+.*/) == nil
    }

    private static func code(_ lines: inout ArraySlice<String>, fence: String, indent: Int) -> String {
        var code: [String] = []
        while let line = lines.popFirst() {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix(fence) { break }
            // One in a list is indented as a whole.
            code.append(String(line.dropFirst(min(indent, line.prefix(while: \.isWhitespace).count))))
        }
        return code.joined(separator: "\n")
    }

    /// An equation on lines of its own. One that isn't closed yet takes the rest.
    private static func equation(_ text: String, _ lines: inout ArraySlice<String>) -> String? {
        guard let (start, end) = [("$$", "$$"), ("\\[", "\\]")].first(where: { text.hasPrefix($0.0) }) else { return nil }
        var latex = String(text.dropFirst(start.count))
        if let close = latex.range(of: end) {
            // Followed by words, it's inside a line.
            guard latex[close.upperBound...].allSatisfy({ $0.isWhitespace || ".,;:".contains($0) }) else { return nil }
            return latex[..<close.lowerBound].trimmingCharacters(in: .whitespaces)
        }
        while let line = lines.popFirst() {
            if let close = line.range(of: end) {
                latex += "\n" + line[..<close.lowerBound]
                break
            }
            latex += "\n" + line
        }
        return latex.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Tables

    private static func isTableRule(_ line: String) -> Bool {
        line.contains("-") && line.contains("|") && line.allSatisfy { "|-: \t".contains($0) }
    }

    private static func table(header: String, _ lines: inout ArraySlice<String>) -> Part {
        let titles = cells(in: header)
        var rows: [[[Span]]] = []
        while let line = lines.first, line.contains("|"), !line.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.removeFirst()
            let row = cells(in: line)
            rows.append((0..<titles.count).map { row.indices.contains($0) ? spans(in: row[$0]) : [] })
        }
        return .table(header: titles.map { spans(in: $0) }, rows: rows)
    }

    /// A bar inside code or an equation, or after a backslash, isn't the edge of a cell.
    private static func cells(in line: String) -> [String] {
        var cells = [""], inside: Character?, isEscaped = false
        for letter in line.trimmingCharacters(in: .whitespaces) {
            if isEscaped {
                cells[cells.count - 1] += letter == "|" ? "|" : "\\\(letter)"
                isEscaped = false
            } else if letter == "\\" {
                isEscaped = true
            } else if letter == "|", inside == nil {
                cells.append("")
            } else {
                if letter == "`" || letter == "$" { inside = inside == letter ? nil : inside ?? letter }
                cells[cells.count - 1].append(letter)
            }
        }
        // One that's never closed was only a sign.
        if inside != nil { cells = line.trimmingCharacters(in: .whitespaces).components(separatedBy: "|") }
        cells = cells.map { $0.trimmingCharacters(in: .whitespaces) }
        if cells.first == "" { cells.removeFirst() }
        if cells.last == "" { cells.removeLast() }
        return cells
    }

    // MARK: Words

    /// - Parameter isSaid: For what the learner wrote, where only code and equations are read.
    static func spans(in text: String, isSaid: Bool = false) -> [Span] {
        var reader = SpanReader(text, isSaid: isSaid)
        return reader.read()
    }

    private struct SpanReader {
        let letters: [Character]
        var place = 0
        var spans: [Span] = []
        var plain = ""
        var isBold = false, isItalic = false

        let isSaid: Bool

        init(_ text: String, isSaid: Bool) { (letters, self.isSaid) = (Array(text), isSaid) }

        mutating func read() -> [Span] {
            while place < letters.count { step() }
            flush()
            return spans
        }

        private mutating func flush() {
            if !plain.isEmpty { spans.append(Span(text: plain, isBold: isBold, isItalic: isItalic)) }
            plain = ""
        }

        private mutating func add(_ text: String, _ kind: Span.Kind) {
            flush()
            spans.append(Span(text: text, kind: kind, isBold: isBold, isItalic: isItalic))
        }

        private func isAt(_ mark: String, _ place: Int) -> Bool {
            let mark = Array(mark)
            return place + mark.count <= letters.count && Array(letters[place..<place + mark.count]) == mark
        }

        private func find(_ mark: String, from start: Int) -> Int? {
            guard start < letters.count else { return nil }
            return (start..<letters.count).first { isAt(mark, $0) }
        }

        private func letter(_ place: Int) -> Character? { letters.indices.contains(place) ? letters[place] : nil }
        private func isSpace(_ place: Int) -> Bool { letter(place)?.isWhitespace ?? true }
        private func isWord(_ place: Int) -> Bool { letter(place).map { $0.isLetter || $0.isNumber } ?? false }

        private mutating func step() {
            let here = letters[place]
            switch here {
            case "\\":
                if isAt("\\(", place), let end = find("\\)", from: place + 2) {
                    add(String(letters[place + 2..<end]).trimmingCharacters(in: .whitespaces), .equation)
                    place = end + 2
                } else if !isSaid, let next = letter(place + 1), "\\`*_{}[]()#+-.!|$~>".contains(next) {
                    plain.append(next)
                    place += 2
                } else {
                    plain.append(here)
                    place += 1
                }
            case "`":
                let mark = isAt("``", place) ? "``" : "`"
                guard let end = find(mark, from: place + mark.count), end > place + mark.count else { return keep() }
                add(String(letters[place + mark.count..<end]), .code)
                place = end + mark.count
            case "$":
                guard let (latex, end) = maths() else { return keep() }
                add(latex, .equation)
                place = end
            case _ where isSaid:
                keep()
            case "*", "_":
                emphasis(here)
            case "[":
                guard let middle = find("](", from: place + 1), let end = find(")", from: middle + 2),
                      let url = url(String(letters[middle + 2..<end])) else { return keep() }
                let label = String(letters[place + 1..<middle])
                add(label.isEmpty ? url.absoluteString : label.replacingOccurrences(of: "**", with: ""), .link(url))
                place = end + 1
            case "h":
                guard !isWord(place - 1), isAt("https://", place) || isAt("http://", place) else { return keep() }
                var end = place
                while end < letters.count, !letters[end].isWhitespace, !"<>\"".contains(letters[end]) { end += 1 }
                while end > place, ".,;:!?)*_".contains(letters[end - 1]) { end -= 1 }
                let text = String(letters[place..<end])
                guard let url = url(text) else { return keep() }
                add(text, .link(url))
                place = end
            default:
                keep()
            }
        }

        private mutating func keep() {
            plain.append(letters[place])
            place += 1
        }

        private func url(_ text: String) -> URL? {
            guard let url = URL(string: text.trimmingCharacters(in: .whitespaces)), ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil else { return nil }
            return url
        }

        /// The LaTeX that starts here, and where it ends. "$5 and $6" isn't any.
        private func maths() -> (String, Int)? {
            if isAt("$$", place) {
                guard let end = find("$$", from: place + 2), end > place + 2 else { return nil }
                return (String(letters[place + 2..<end]).trimmingCharacters(in: .whitespacesAndNewlines), end + 2)
            }
            guard !isSpace(place + 1) else { return nil }
            var end = place + 1
            while end < letters.count, letters[end] != "$" || letters[end - 1] == "\\" { end += 1 }
            guard end < letters.count, end > place + 1, !isSpace(end - 1), !(letter(end + 1)?.isNumber ?? false) else { return nil }
            return (String(letters[place + 1..<end]), end + 1)
        }

        /// Turns bold or italic on if there's an end to it, or off.
        private mutating func emphasis(_ mark: Character) {
            let isDouble = letter(place + 1) == mark, size = isDouble ? 2 : 1
            // In a_name or 2 * 3, it's only a sign.
            let isInWord = mark == "_" && isWord(place - 1) && isWord(place + size)
            let isOn = isDouble ? isBold : isItalic
            let opens = !isOn && !isSpace(place + size) && !isInWord && hasEnd(mark, isDouble, from: place + size)
            let closes = isOn && !isSpace(place - 1) && !isInWord
            guard opens || closes else {
                plain += String(repeating: mark, count: size)
                place += size
                return
            }
            flush()
            if isDouble { isBold.toggle() } else { isItalic.toggle() }
            place += size
        }

        private func hasEnd(_ mark: Character, _ isDouble: Bool, from start: Int) -> Bool {
            var place = start
            while place < letters.count {
                guard letters[place] == mark else { place += 1; continue }
                let run = letters[place...].prefix { $0 == mark }.count
                if !isSpace(place - 1), place > start, isDouble ? run >= 2 : run % 2 == 1 { return true }
                place += run
            }
            return false
        }
    }
}
