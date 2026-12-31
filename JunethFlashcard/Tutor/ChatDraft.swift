import AppKit

/// What's in the box where the learner writes to the tutor. It's Markdown to everything else, and here it's what the box
/// draws: lines with code and equations in them, code blocks and equation blocks.
struct ChatDraft: Equatable {
    enum Part: Equatable {
        case line(RichText)
        case code(String)
        case equation(String)
    }

    var parts: [Part]

    /// What a paragraph is, on all of its letters and the break at its end. A line has none.
    static let block = NSAttributedString.Key("JunethDraftBlock")
    static let code = "code", equation = "equation"
    /// Breaks a line inside a code block, which is one paragraph, so that its box is drawn in one piece.
    static let lineBreak = "\u{2028}"

    // MARK: Markdown

    init(reading markdown: String) {
        var lines = markdown.replacing("\r\n", with: "\n").components(separatedBy: "\n")[...]
        parts = []
        while let line = lines.popFirst() {
            let text = line.trimmingCharacters(in: .whitespaces), fence = String(text.prefix(3))
            if fence == "```" || fence == "~~~", !text.dropFirst(3).contains(text.prefix(1)) {
                let end = lines.firstIndex { $0.trimmingCharacters(in: .whitespaces).hasPrefix(fence) } ?? lines.endIndex
                parts.append(.code(lines[..<end].joined(separator: "\n")))
                lines = lines[end...].dropFirst()
            } else if text.hasPrefix("$$"), text.count > 4, text.hasSuffix("$$"), !text.dropFirst(2).dropLast(2).contains("$$") {
                parts.append(.equation(text.dropFirst(2).dropLast(2).trimmingCharacters(in: .whitespaces)))
            } else if text == "$$", let end = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "$$" }) {
                parts.append(.equation(lines[..<end].joined(separator: " ").trimmingCharacters(in: .whitespaces)))
                lines = lines[end...].dropFirst()
            } else {
                parts.append(.line(RichText(runs: ChatMarkdown.spans(in: line, isSaid: true).map { span in
                    switch span.kind {
                    case .equation: .equation(span.text)
                    case .code: .init(text: span.text, styles: .code)
                    case .text, .link: .init(text: span.text)
                    }
                })))
            }
        }
    }

    var markdown: String {
        parts.map { part in
            switch part {
            case .line(let text): text.runs.map(Self.markdown).joined()
            case .code(let code):
                // A fence that isn't in the code itself.
                code.contains("```") ? "~~~\n\(code)\n~~~" : "```\n\(code)\n```"
            case .equation(let latex): "$$\(latex)$$"
            }
        }.joined(separator: "\n")
    }

    private static func markdown(_ run: RichText.Run) -> String {
        if run.isEquation { return "$\(run.text)$" }
        guard run.styles.contains(.code) else { return run.text }
        let mark = run.text.contains("`") ? "``" : "`"
        return mark + run.text + mark
    }

    // MARK: In the text view

    init(_ text: NSAttributedString) {
        parts = Self.paragraphs(of: text.string as NSString).map { range in
            let line = text.attributedSubstring(from: range)
            let kind = range.location < text.length ? text.attribute(Self.block, at: range.location, effectiveRange: nil) as? String : nil
            let words = line.richText
            if kind == Self.code { return .code(words.copied.replacing(Self.lineBreak, with: "\n")) }
            // With anything typed beside it, it's an equation in a line.
            if kind == Self.equation, words.length == 1, let latex = words.equation(at: 0) { return .equation(latex) }
            return .line(RichText(runs: words.runs.map { run in
                RichText.Run(text: run.text, styles: run.styles.intersection([.code, .equation]))
            }))
        }
    }

    /// Where each paragraph is, without the break at its end. There's always one, which can be empty.
    static func paragraphs(of text: NSString) -> [NSRange] {
        var ranges: [NSRange] = [], start = 0
        while true {
            let end = text.range(of: "\n", range: NSRange(location: start, length: text.length - start))
            guard end.location != NSNotFound else { return ranges + [NSRange(location: start, length: text.length - start)] }
            ranges.append(NSRange(location: start, length: end.location - start))
            start = NSMaxRange(end)
        }
    }

    func styled(_ look: ChatLook) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (index, part) in parts.enumerated() {
            let text = Self.styled(part, look)
            if index < parts.count - 1 { text.append(NSAttributedString(string: "\n", attributes: Self.attributes(atEndOf: text, part, look))) }
            result.append(text)
        }
        return result
    }

    private static func styled(_ part: Part, _ look: ChatLook) -> NSMutableAttributedString {
        switch part {
        case .line(let text): NSMutableAttributedString(attributedString: look.draft.string(text))
        case .code(let code): NSMutableAttributedString(string: code.replacing("\n", with: lineBreak), attributes: codeAttributes(look))
        case .equation(let latex):
            NSMutableAttributedString(string: RichText.equationMark, attributes: equationAttributes(look).merging(
                [.attachment: InlineEquation(latex, look.draft, ink: look.ink, isBlock: true)]) { $1 })
        }
    }

    /// The break belongs to its paragraph, so it's set as that is.
    private static func attributes(atEndOf text: NSAttributedString, _ part: Part, _ look: ChatLook) -> [NSAttributedString.Key: Any] {
        switch part {
        case .code: return codeAttributes(look)
        case .equation: return equationAttributes(look)
        case .line:
            var attributes = look.draft.attributes([])
            if text.length > 0 { attributes[.paragraphStyle] = text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) }
            return attributes
        }
    }

    static func codeAttributes(_ look: ChatLook) -> [NSAttributedString.Key: Any] {
        var attributes = look.draftCode.attributes([])
        let paragraph = NSMutableParagraphStyle(), room: CGFloat = 12
        paragraph.minimumLineHeight = look.code.lineHeight
        paragraph.maximumLineHeight = look.code.lineHeight
        (paragraph.firstLineHeadIndent, paragraph.headIndent, paragraph.tailIndent) = (room, room, -room)
        paragraph.lineBreakMode = .byCharWrapping
        attributes[.paragraphStyle] = paragraph
        attributes[.box] = look.draftBack.nsColor
        attributes[block] = code
        return attributes
    }

    private static func equationAttributes(_ look: ChatLook) -> [NSAttributedString.Key: Any] {
        var attributes = look.draft.attributes([])
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = look.body.lineHeight
        paragraph.alignment = .center
        attributes[.paragraphStyle] = paragraph
        attributes[block] = equation
        return attributes
    }
}

extension ChatLook {
    /// Behind code in the box. Its glass is a little darker than the panel, so this has to be too.
    var draftBack: RGB { sheet.mixed(with: ink, 0.12) }
    /// How the box sets what's written in it, which is as on a card.
    var draft: TextLook { TextLook(style: body, ink: ink, pill: draftBack, wash: draftBack, faded: faded) }
    var draftCode: TextLook { TextLook(style: code, ink: ink, pill: draftBack, wash: draftBack, faded: faded) }
}
