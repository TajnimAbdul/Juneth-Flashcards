import Foundation
import MCP

/// Something Claude asked for that can't be done, in words it can act on.
nonisolated struct ToolError: LocalizedError, Hashable {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// How a card's sides are read and written by Claude. Both go the same way, so nothing is lost by reading a side and
/// writing it back.
nonisolated enum CardFormat {
    static let guide = """
    A card has a title, which is shown above it and in lists, and two sides. The title isn't on either side: it's not the \
    block of the kind title that a side starts with. A card without one goes by the first line of its front.
    A side of a card is a list of blocks, from top to bottom. Each has a "kind": title, subtitle, heading, strong, \
    body, bullet, code, equation, separator, image or video. The first block is always a title, and there's only one. Its "text" can be empty \
    when the side starts with something else, such as code or an equation.
    "text" is a string, or a list of parts to style words inside a line: \
    [{"text": "Use "}, {"text": "heapq", "styles": ["code"]}]. The styles are bold, italic and code. Markdown isn't \
    read, so ** and ` would show as they are.
    Maths is LaTeX without dollar signs, which would show as they are too. An "equation" block has its LaTeX as its \
    "text", and is drawn large in the middle of the card. An equation inside a line is a part with "equation" in place of \
    "text": [{"text": "It takes "}, {"equation": "O(n \\log n)"}, {"text": " time."}]. LaTeX that can't be drawn is refused.
    Each block is one paragraph or list item; only code usually has line breaks.
    Optional: "level" (0 to 2) indents a bullet. "decoration" is "focus" for a bar beside the block, or "block" for a \
    box around it. "weight" is for a separator, which has no text: extraLight, light, regular or heavy.
    Images and videos have no text either. An "image" has a "file", and a "size": fill (cropped to a wide band), fit or \
    large. Only the user can add a new image, by pasting it in the app, so keep the file as it was read. It can be moved, \
    resized, left out, or put on another card. A "video" has a YouTube link as its "url".
    """

    // MARK: Writing

    static func value(_ blocks: [Block]) -> Value { .array(blocks.map(value)) }

    private static func value(_ block: Block) -> Value {
        var fields: [String: Value] = ["kind": .string(block.kind.rawValue)]
        if block.kind == .separator {
            fields["weight"] = .string((block.weight ?? .regular).rawValue)
        } else if let picture = block.picture {
            fields["file"] = .string(picture.file)
            fields["size"] = .string(picture.size.rawValue)
        } else if let video = block.video {
            fields["url"] = .string(video.link.absoluteString)
        } else {
            fields["text"] = value(block.text)
        }
        if block.kind == .bullet, block.level > 0 { fields["level"] = .int(block.level) }
        if let decoration = block.decoration { fields["decoration"] = .string(decoration.rawValue) }
        return .object(fields)
    }

    private static func value(_ text: RichText) -> Value {
        guard text.runs.contains(where: { !$0.styles.isEmpty }) else { return .string(text.string) }
        return .array(text.runs.map { run in
            if run.isEquation { return .object(["equation": .string(run.text)]) }
            var part: [String: Value] = ["text": .string(run.text)]
            if !run.styles.isEmpty { part["styles"] = .array(run.styles.savedNames.map(Value.string)) }
            return .object(part)
        })
    }

    // MARK: Reading

    /// - Parameters:
    ///   - name: What the side is called in a message about what's wrong with it.
    ///   - picture: Finds an image by its file.
    static func blocks(_ value: Value, _ name: String, picture: (String) -> Picture?) throws -> [Block] {
        guard let list = value.arrayValue else { throw ToolError("\(name) must be a list of blocks.") }
        let blocks = try list.enumerated().map { try block($1, "\(name), block \($0 + 1)", picture) }
        guard let first = blocks.first else { return [Block(.title)] }
        guard first.kind == .title else {
            throw ToolError("\(name): the first block must be a title. Give it an empty text to start with something else.")
        }
        if let extra = blocks.dropFirst().firstIndex(where: { $0.kind == .title }) {
            throw ToolError("\(name), block \(extra + 1): only the first block can be a title. Use subtitle or heading.")
        }
        return blocks
    }

    private static func block(_ value: Value, _ place: String, _ picture: (String) -> Picture?) throws -> Block {
        guard let fields = value.objectValue else { throw ToolError("\(place) must be an object with a kind and text.") }
        try check(fields, ["kind", "text", "level", "decoration", "weight", "file", "size", "url"], place)
        guard let kind: Block.Kind = try choice(fields["kind"], "kind", Block.Kind.allCases, place) else {
            throw ToolError("\(place) has no kind. \(allowed("kind", Block.Kind.allCases))")
        }
        var block = Block(kind)
        block.decoration = try choice(fields["decoration"], "decoration", [Block.Decoration.focus, .block], place)
        let weight: Block.Weight? = try choice(fields["weight"], "weight", Block.Weight.allCases, place)
        let text = try fields["text"].map { try richText($0, place) } ?? RichText()
        for (field, owner) in [("file", Block.Kind.image), ("size", .image), ("url", .video)] where kind != owner && fields[field]?.isNull == false {
            throw ToolError("\(place): only \(owner == .image ? "an image" : "a video") can have a \(field).")
        }
        if kind.isMedia {
            guard text.isEmpty, weight == nil, block.decoration == nil, (fields["level"] ?? .null).isNull || fields["level"] == 0 else {
                throw ToolError("\(place): \(kind == .image ? "an image can only have a file and a size" : "a video can only have a url").")
            }
        }
        if kind == .image {
            guard let file = fields["file"]?.stringValue else { throw ToolError("\(place) has no file.") }
            guard var found = picture(file) else {
                throw ToolError("\(place): there's no image \(file) on any card. Only the user can add a new one, by pasting it in the app.")
            }
            found.size = try choice(fields["size"], "size", Picture.Size.allCases, place) ?? .fit
            block.picture = found
            return block
        }
        if kind == .video {
            guard let video = fields["url"]?.stringValue.flatMap(Video.init(link:)) else {
                throw ToolError("\(place): url must be a link to a YouTube video.")
            }
            block.video = video
            return block
        }
        if kind == .separator {
            guard text.isEmpty else { throw ToolError("\(place): a separator can't have text.") }
            block.weight = weight ?? .regular
            return block
        }
        guard fields["text"] != nil else { throw ToolError("\(place) has no text.") }
        guard weight == nil else { throw ToolError("\(place): only a separator can have a weight.") }
        block.text = text
        if kind.isSource, text.runs.contains(where: { !$0.styles.isEmpty }) {
            throw ToolError("\(place): the text of \(kind == .code ? "a code" : "an equation") block must be plain, without styles or equations in it.")
        }
        if kind == .equation { try check(latex: text.string, place) }
        if let level = fields["level"], !level.isNull {
            guard let level = level.intValue, (0...Block.deepestLevel).contains(level) else {
                throw ToolError("\(place): level must be 0, 1 or 2.")
            }
            guard kind == .bullet || level == 0 else { throw ToolError("\(place): only a bullet can have a level.") }
            block.level = level
        }
        return block
    }

    private static func richText(_ value: Value, _ place: String) throws -> RichText {
        if let text = value.stringValue { return RichText(clean(text)) }
        guard let parts = value.arrayValue else { throw ToolError("\(place): text must be a string or a list of parts.") }
        return RichText(runs: try parts.map { part in
            guard let fields = part.objectValue else { throw ToolError("\(place): each part of the text must be an object.") }
            try check(fields, ["text", "styles", "equation"], place)
            if let latex = fields["equation"], !latex.isNull {
                guard let latex = latex.stringValue, (fields["text"] ?? .null).isNull, (fields["styles"] ?? .null).isNull || fields["styles"] == [] else {
                    throw ToolError("\(place): a part with an equation can only have its LaTeX, without a text or styles.")
                }
                try check(latex: latex, place)
                return .equation(latex)
            }
            guard let text = fields["text"]?.stringValue else {
                throw ToolError("\(place): each part of the text must have a text or an equation.")
            }
            guard let names = (fields["styles"] ?? .array([])).arrayValue?.map(\.stringValue) else {
                throw ToolError("\(place): styles must be a list.")
            }
            let styles = try names.map { name in
                guard let name, let style = InlineStyles(savedName: name), style != .equation else {
                    throw ToolError("\(place) has a style that isn't known. The styles are bold, italic and code.")
                }
                return style
            }
            return .init(text: clean(text), styles: InlineStyles(styles))
        })
    }

    private static func check(latex: String, _ place: String) throws {
        guard latex.contains(where: { !$0.isWhitespace }) else { throw ToolError("\(place) has an equation without any LaTeX.") }
        if latex.contains("$") { throw ToolError("\(place): leave out the dollar signs around the LaTeX.") }
        if let problem = Latex.problem(in: latex) { throw ToolError("\(place): this LaTeX can't be drawn: \(latex). \(problem).") }
    }

    private static func clean(_ text: String) -> String { text.replacing("\r\n", with: "\n") }

    private static func check(_ fields: [String: Value], _ known: Set<String>, _ place: String) throws {
        if let extra = fields.keys.sorted().first(where: { !known.contains($0) }) {
            throw ToolError("\(place) has \"\(extra)\", which isn't known. It can have \(known.sorted().joined(separator: ", ")).")
        }
    }

    private static func choice<T: RawRepresentable<String>>(_ value: Value?, _ name: String, _ all: [T], _ place: String) throws -> T? {
        guard let value, !value.isNull else { return nil }
        guard let choice = value.stringValue.flatMap(T.init) else {
            throw ToolError("\(place) has a \(name) that isn't known: \(value.stringValue ?? "not a string"). \(allowed(name, all))")
        }
        return choice
    }

    private static func allowed<T: RawRepresentable<String>>(_ name: String, _ all: [T]) -> String {
        "The \(name) can be \(all.map(\.rawValue).joined(separator: ", "))."
    }
}

nonisolated extension [Block] {
    /// Takes on the IDs of the blocks these were rewritten from, so that the history shows what really changed. Those
    /// that say the same go first, then those in between that are most alike.
    func matched(to old: [Block]) -> [Block] {
        var blocks = self, partner: [Int: Int] = [:]
        func isSame(_ a: Block, _ b: Block) -> Bool { a.text == b.text && BlockChange.Style(a) == .init(b) }

        var removed = Set<Int>(), added = Set<Int>()
        for change in difference(from: old, by: isSame) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): added.insert(offset)
            }
        }
        let keptOld = old.indices.filter { !removed.contains($0) }, keptNew = indices.filter { !added.contains($0) }
        for (a, b) in zip(keptOld, keptNew) { partner[b] = a }

        var spare = removed
        // Moved somewhere else as it was.
        for index in added.sorted() {
            if let match = spare.sorted().first(where: { isSame(old[$0], self[index]) }) {
                partner[index] = match
                spare.remove(match)
            }
        }
        for index in added.sorted() where partner[index] == nil {
            // The title is always the title.
            var best: (place: Int, likeness: Double)? = index == 0 && spare.contains(0) ? (0, 1) : nil
            for place in spare.sorted() where index > 0 && place > 0 {
                let likeness = Self.likeness(old[place], self[index])
                if likeness > Swift.max(0.4, best?.likeness ?? 0) { best = (place, likeness) }
            }
            if let best {
                partner[index] = best.place
                spare.remove(best.place)
            }
        }
        for (index, match) in partner { blocks[index].id = old[match].id }
        return blocks
    }

    /// The share of words two blocks have in common, from 0 to 1.
    private static func likeness(_ a: Block, _ b: Block) -> Double {
        if !a.kind.hasText || !b.kind.hasText { return a.kind == b.kind && a.picture?.file == b.picture?.file && a.video?.id == b.video?.id ? 1 : 0 }
        let words = [a, b].map { Set($0.text.string.lowercased().split { !$0.isLetter && !$0.isNumber }) }
        let all = words[0].union(words[1]).count
        return all == 0 ? 0 : Double(words[0].intersection(words[1]).count) / Double(all)
    }
}
