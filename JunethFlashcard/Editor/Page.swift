import Foundation

/// One side of a card while it's being written: its blocks, and where the caret is. What each key does to
/// them is worked out here, away from any views.
///
/// The first block is always the title, and the only one. Whatever takes its place becomes it, apart from code,
/// equations and blocks without text, which stay under it.
nonisolated struct Page: Equatable, Sendable {
    private(set) var blocks: [Block]
    /// The block the caret is in. One without text, such as a separator or an image, is selected whole instead.
    private(set) var focus: Block.ID
    /// What's selected in that block. Empty for a plain caret.
    private(set) var selection: Range<Int>
    /// Whole blocks that are selected together: the one it started from, and the one it has got to. The focus stays
    /// where it is meanwhile, as something has to take the keys.
    private var span: Span?

    private struct Span: Equatable, Sendable {
        var anchor: Block.ID
        var head: Block.ID
    }

    /// What the next letter is set in, once the learner has asked for something other than its surroundings.
    private(set) var typing: InlineStyles?

    init(_ blocks: [Block], caret: Int? = nil) {
        let blocks = blocks.titled, first = blocks[0]
        self.blocks = blocks
        focus = first.id
        let caret = caret ?? first.text.length
        selection = caret..<caret
    }

    var index: Int { blocks.firstIndex { $0.id == focus } ?? 0 }

    var isInTitle: Bool { index == 0 }

    var block: Block {
        get { blocks[index] }
        set { blocks[index] = newValue }
    }

    var typingStyles: InlineStyles {
        block.kind.isSource ? [] : typing ?? block.text.styles(before: selection.lowerBound)
    }

    // MARK: Caret

    /// Puts the caret on a new line above the block at `index`, or at the end of the page. A blank line that's
    /// already there will do. Nothing goes above the title.
    mutating func openLine(at index: Int) {
        let index = max(1, index)
        let above = blocks.indices.contains(index - 1) ? blocks[index - 1] : nil
        let below = blocks.indices.contains(index) ? blocks[index] : nil
        if let above, above.isBlank, !above.kind.isSource { return moveToEnd(of: index - 1) }
        if let below, below.isBlank, !below.kind.isSource { return putCaret(in: index, at: 0) }
        var line = Block(.body)
        // Inside a list, a bar or a box, it's one more line of it.
        if let above, let below {
            if above.kind == .bullet, below.kind == .bullet {
                line.kind = .bullet
                line.level = below.level
            }
            if above.decoration == below.decoration { line.decoration = above.decoration }
        }
        blocks.insert(line, at: index)
        putCaret(in: index, at: 0)
    }

    /// Takes away a line with nothing on it, but never the title. A caret in it goes to the line above.
    mutating func removeBlank(_ id: Block.ID) {
        guard let index = blocks.firstIndex(where: { $0.id == id }), index > 0, blocks[index].isBlank else { return }
        if focus == id { moveToEnd(of: index - 1) }
        blocks.remove(at: index)
    }

    /// Moves a block to another place, counted without it. The caret stays in the block it's in. In the title's
    /// place, the block becomes the title and the old one goes under it as Body. The title itself doesn't move.
    mutating func move(_ id: Block.ID, to place: Int) {
        guard let index = blocks.firstIndex(where: { $0.id == id }), index > 0 else { return }
        var block = blocks.remove(at: index)
        guard place <= 0, block.kind.canBeTitle else {
            return blocks.insert(block, at: max(1, min(place, blocks.count)))
        }
        block.makeTitle()
        if blocks[0].text.isEmpty {
            // Nothing to keep.
            let hadCaret = focus == blocks[0].id
            blocks[0] = block
            if hadCaret { moveToEnd(of: 0) }
        } else {
            blocks[0].kind = .body
            blocks.insert(block, at: 0)
        }
    }

    mutating func select(_ range: Range<Int>, in id: Block.ID) {
        guard let target = blocks.first(where: { $0.id == id }) else { return }
        focus = id
        selection = range.clamped(to: 0..<target.text.length + 1)
        typing = nil
        span = nil
    }

    private mutating func putCaret(in index: Int, at offset: Int) {
        focus = blocks[index].id
        selection = offset..<offset
        typing = nil
        span = nil
    }

    // MARK: Selected blocks

    /// Where the blocks that are selected as a whole are. `nil` while there's only a caret, or text selected inside a block.
    var selectedBlocks: Range<Int>? {
        guard let span, let anchor = blocks.firstIndex(where: { $0.id == span.anchor }),
              let head = blocks.firstIndex(where: { $0.id == span.head }) else { return nil }
        return min(anchor, head)..<max(anchor, head) + 1
    }

    /// The block that extending the selection moves on from.
    var head: Block.ID { span?.head ?? focus }

    mutating func selectBlocks(from anchor: Block.ID, to head: Block.ID) {
        span = Span(anchor: anchor, head: head)
        selection = selection.lowerBound..<selection.lowerBound
        typing = nil
    }

    mutating func selectAllBlocks() { selectBlocks(from: blocks[0].id, to: blocks[blocks.count - 1].id) }

    /// Makes the selection reach a block, from where it started or from the caret.
    mutating func extendBlocks(to id: Block.ID) { selectBlocks(from: span?.anchor ?? focus, to: id) }

    /// Moves the end of the selection by some blocks, as far as the page goes.
    mutating func extendBlocks(by step: Int) {
        guard let from = blocks.firstIndex(where: { $0.id == head }) else { return }
        extendBlocks(to: blocks[max(0, min(from + step, blocks.count - 1))].id)
    }

    /// Leaves the caret where it was.
    mutating func deselectBlocks() { span = nil }

    /// The title is always there, so it's only emptied. Otherwise the caret goes to the end of the line above.
    mutating func deleteBlocks() {
        guard let range = selectedBlocks else { return }
        if range.lowerBound == 0 {
            blocks[0].text = RichText()
            blocks[0].decoration = nil
            blocks.removeSubrange(1..<range.upperBound)
            putCaret(in: 0, at: 0)
        } else {
            blocks.removeSubrange(range)
            moveToEnd(of: range.lowerBound - 1)
        }
    }

    /// Makes way for what's typed or pasted over the selected blocks.
    private mutating func replaceBlocks() {
        guard let range = selectedBlocks else { return }
        deleteBlocks()
        if range.lowerBound > 0 {
            blocks.insert(Block(.body), at: range.lowerBound)
            putCaret(in: range.lowerBound, at: 0)
        }
    }

    /// Puts in blocks that were copied. They take the place of the selected ones or of an empty line, or else go below the
    /// line with the caret in it, or above it from its very start.
    mutating func insert(_ copied: [Block]) {
        guard !copied.isEmpty else { return }
        replaceBlocks()
        if !selection.isEmpty { delete(selection) }
        var new = copied.map { block in
            var block = block
            block.id = UUID()
            if block.kind == .title { block.kind = .subtitle }
            return block
        }
        let index = index, isEmpty = block.kind.hasText && block.text.isEmpty
        let start: Int
        if isInTitle, isEmpty, new[0].kind.canBeTitle {
            new[0].makeTitle()
            start = 0
            blocks.replaceSubrange(0..<1, with: new)
        } else if isEmpty, !isInTitle {
            start = index
            blocks.replaceSubrange(index..<index + 1, with: new)
        } else {
            start = !isInTitle && block.kind.hasText && selection.lowerBound == 0 ? index : index + 1
            blocks.insert(contentsOf: new, at: start)
        }
        moveToEnd(of: start + new.count - 1)
    }

    /// Moves blocks that follow each other to another place, counted without them. None of them becomes the title.
    mutating func move(_ ids: [Block.ID], to place: Int) {
        if ids.count == 1 { return move(ids[0], to: place) }
        let moving = blocks.filter { ids.contains($0.id) }
        blocks.removeAll { ids.contains($0.id) }
        blocks.insert(contentsOf: moving, at: max(1, min(place, blocks.count)))
    }

    /// Those of the selected blocks that can be set in another style.
    private var styledBlocks: [Int]? { selectedBlocks.map { $0.filter { blocks[$0].kind.hasText && !blocks[$0].kind.isSource } } }

    // MARK: Typing

    /// Takes on what a text view has just made of a block.
    mutating func take(_ text: RichText, selection: Range<Int>, in id: Block.ID) {
        guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
        blocks[index].text = text
        focus = id
        self.selection = selection
        typing = nil
        span = nil
    }

    /// Types text at the caret. Each line of it becomes a block, except in code or an equation block. On a block
    /// without text, it goes on a new line below.
    ///
    /// - Parameter readsEquations: Whether what's between dollar signs is an equation, as in text that's pasted.
    mutating func insert(_ string: String, readsEquations: Bool = false) {
        replaceBlocks()
        if !block.kind.hasText { leaveBlock() }
        let string = block.kind == .equation && readsEquations ? Self.withoutDelimiters(string) : string
        let lines = block.kind.isSource ? [string] : string.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        for (number, line) in lines.enumerated() {
            if number > 0 { pressReturn() }
            let styles = typing
            let isPlain = !readsEquations || block.kind.isSource || typingStyles.contains(.code)
            let text = isPlain ? RichText(line, typingStyles) : RichText(readingEquationsIn: line, typingStyles)
            block.text.replace(selection, with: text)
            putCaret(in: index, at: selection.lowerBound + text.length)
            typing = styles
        }
    }

    /// LaTeX copied from elsewhere often comes between signs that say it's an equation, which this block does already.
    private static func withoutDelimiters(_ string: String) -> String {
        let string = string.trimmingCharacters(in: .whitespacesAndNewlines)
        for (start, end) in [("$$", "$$"), ("\\[", "\\]"), ("\\(", "\\)"), ("$", "$")]
        where string.count > start.count + end.count && string.hasPrefix(start) && string.hasSuffix(end) {
            return string.dropFirst(start.count).dropLast(end.count).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return string
    }

    mutating func delete(_ range: Range<Int>) {
        block.text.replace(range, with: RichText())
        putCaret(in: index, at: range.lowerBound)
    }

    // MARK: Keys

    mutating func pressReturn() {
        if block.kind == .code { return insert("\n") }
        if block.kind == .equation, block.text.isEmpty { return block.kind = .body }
        if !block.kind.hasText || block.kind == .equation { return leaveBlock() }
        if !selection.isEmpty { delete(selection) }
        if block.text.isEmpty {
            if block.kind == .bullet {
                block.kind = .body
                block.level = 0
                return
            }
            if block.decoration != nil, !block.kind.isHeading {
                block.decoration = nil
                return
            }
        }

        let text = block.text, caret = selection.lowerBound, isTitle = isInTitle
        if caret == 0, !text.isEmpty {
            // The line moves down whole, below a new empty one.
            var above = Block(isTitle ? .title : block.kind.isHeading ? .body : block.kind, decoration: block.decoration)
            above.level = block.level
            if isTitle { block.kind = .body }
            blocks.insert(above, at: index)
            return
        }
        var below = block
        below.id = UUID()
        below.text = text[caret..<text.length]
        if isTitle || (below.text.isEmpty && below.kind.isHeading) { below.kind = .body }
        block.text = text[0..<caret]
        blocks.insert(below, at: index + 1)
        putCaret(in: index + 1, at: 0)
    }

    /// Goes on to a new line below the block, leaving the block itself as it is.
    mutating func leaveBlock() {
        if let range = selectedBlocks { focus = blocks[range.upperBound - 1].id }
        blocks.insert(Block(.body), at: index + 1)
        putCaret(in: index + 1, at: 0)
    }

    /// Backspace where the text view has nothing of its own to delete.
    mutating func pressBackspaceAtStart() {
        let index = index, block = block
        if isInTitle {
            // An empty title gives its place to the line below.
            if block.text.isEmpty, blocks.count > 1, blocks[1].kind.canBeTitle { removeTitle() } else { self.block.decoration = nil }
        } else if !block.kind.hasText {
            blocks.remove(at: index)
            moveToEnd(of: index - 1)
        } else if block.kind.isSource {
            if block.text.isEmpty { self.block.kind = .body } else { moveToEnd(of: index - 1) }
        } else if block.kind != .body {
            self.block.kind = .body
            self.block.level = 0
        } else if let decoration = block.decoration, blocks[index - 1].decoration != decoration {
            self.block.decoration = nil
        } else {
            let above = blocks[index - 1]
            if index == 1, above.text.isEmpty {
                removeTitle()
            } else if !above.kind.hasText, block.text.isEmpty {
                // Takes back the Return that made the line.
                blocks.remove(at: index)
                putCaret(in: index - 1, at: 0)
            } else if above.kind.isMedia {
                // Only selected at first, as it's more of a loss than a separator.
                moveToEnd(of: index - 1)
            } else if above.text.isEmpty {
                // This also takes away a separator.
                blocks.remove(at: index - 1)
            } else if !above.kind.isSource || block.text.isEmpty {
                blocks[index - 1].text = above.text + block.text
                blocks.remove(at: index)
                putCaret(in: index - 1, at: above.text.length)
            } else {
                moveToEnd(of: index - 1)
            }
        }
    }

    /// The line below becomes the title.
    private mutating func removeTitle() {
        blocks.removeFirst()
        blocks[0].makeTitle()
        putCaret(in: 0, at: 0)
    }

    /// Forward delete where the text view has nothing of its own to delete.
    mutating func pressDeleteAtEnd() {
        let index = index
        if !block.kind.hasText {
            blocks.remove(at: index)
            return index < blocks.count ? putCaret(in: index, at: 0) : moveToEnd(of: index - 1)
        }
        guard index + 1 < blocks.count else { return }
        let below = blocks[index + 1]
        if below.kind == .separator {
            blocks.remove(at: index + 1)
        } else if below.kind.isMedia, !block.text.isEmpty || index == 0 {
            putCaret(in: index + 1, at: 0)
        } else if block.text.isEmpty, index == 0 {
            if below.kind.canBeTitle { removeTitle() }
        } else if block.text.isEmpty {
            blocks.remove(at: index)
            putCaret(in: index, at: 0)
        } else if below.text.isEmpty || (!block.kind.isSource && !below.kind.isSource) {
            block.text = block.text + below.text
            blocks.remove(at: index + 1)
        }
    }

    private mutating func moveToEnd(of index: Int) {
        guard blocks.indices.contains(index) else { return }
        putCaret(in: index, at: blocks[index].text.length)
    }

    mutating func pressTab(isBackwards: Bool) {
        if let range = selectedBlocks {
            for index in range where blocks[index].kind == .bullet {
                blocks[index].level = min(Block.deepestLevel, max(0, blocks[index].level + (isBackwards ? -1 : 1)))
            }
            return
        }
        switch block.kind {
        case .bullet: block.level = min(Block.deepestLevel, max(0, block.level + (isBackwards ? -1 : 1)))
        case .code: if !isBackwards { insert("    ") }
        default: break
        }
    }

    // MARK: Commands

    /// The title keeps its kind, and no other line can have it.
    mutating func setKind(_ kind: Block.Kind) {
        if let styledBlocks {
            for index in styledBlocks where index > 0 && kind != .title {
                if kind != .bullet { blocks[index].level = 0 }
                blocks[index].kind = kind
            }
            return
        }
        if kind.isSource {
            if block.text.isEmpty, !isInTitle {
                block.kind = kind
                block.level = 0
                block.decoration = nil
                putCaret(in: index, at: 0)
            } else {
                blocks.insert(Block(kind), at: index + 1)
                putCaret(in: index + 1, at: 0)
            }
        } else if !isInTitle, kind != .title {
            if kind != .bullet { block.level = 0 }
            block.kind = kind
        }
    }

    mutating func insertSeparator(_ weight: Block.Weight) { insertWhole(.separator(weight)) }

    /// Puts a block without text in place of an empty line, below a line with text in it, or above one from its very
    /// start. It's then selected.
    mutating func insertWhole(_ new: Block) {
        replaceBlocks()
        if !selection.isEmpty { delete(selection) }
        let index = index
        if isInTitle {
            blocks.insert(new, at: 1)
        } else if !block.kind.hasText {
            blocks.insert(new, at: index + 1)
        } else if block.text.isEmpty {
            blocks[index] = new
        } else {
            blocks.insert(new, at: selection.lowerBound == 0 ? index : index + 1)
        }
        focus = new.id
        selection = 0..<0
        typing = nil
        span = nil
    }

    mutating func resize(_ id: Block.ID, to size: Picture.Size) {
        if let index = blocks.firstIndex(where: { $0.id == id }) { blocks[index].picture?.size = size }
    }

    mutating func toggle(_ decoration: Block.Decoration) {
        if let styledBlocks {
            let isOn = styledBlocks.allSatisfy { blocks[$0].decoration == decoration }
            for index in styledBlocks { blocks[index].decoration = isOn ? nil : decoration }
            return
        }
        guard !block.kind.isSource, block.kind.hasText else { return }
        block.decoration = block.decoration == decoration ? nil : decoration
    }

    /// Changes the selected words, or what's typed next when nothing is selected.
    mutating func toggle(_ style: InlineStyles) {
        if let styledBlocks {
            let isOn = styledBlocks.allSatisfy { blocks[$0].text.isAll(style) }
            for index in styledBlocks { blocks[index].text.set(style, to: !isOn, in: 0..<blocks[index].text.length) }
            return
        }
        guard !block.kind.isSource, block.kind.hasText else { return }
        if selection.isEmpty {
            typing = typingStyles.symmetricDifference(style)
        } else {
            block.text.toggle(style, in: selection)
        }
    }

    /// Ends bold and italic for what's typed next. What's already there stays as it is.
    mutating func typePlain() {
        if selectedBlocks == nil, selection.isEmpty, !typingStyles.isEmpty { typing = [] }
    }

    /// Goes on in plain text after inline code. Returns whether the caret was at the end of any.
    @discardableResult
    mutating func leaveInlineCode() -> Bool {
        let caret = selection.lowerBound, text = block.text
        guard selection.isEmpty, typingStyles.contains(.code),
              caret == text.length || !text.styles(before: caret + 1).contains(.code) else { return false }
        typing = typingStyles.subtracting(.code)
        return true
    }

    // MARK: Equations in a line

    /// Puts an empty equation at the caret, which goes after it. Returns where it is.
    mutating func insertEquation() -> Int? {
        guard !block.kind.isSource else { return nil }
        if !block.kind.hasText { leaveBlock() }
        let place = selection.lowerBound, styles = typingStyles.subtracting(.code)
        block.text.replace(selection, with: RichText(runs: [.equation("")]))
        putCaret(in: index, at: place + 1)
        typing = styles
        return place
    }

    /// Changes the LaTeX of the equation at a place. `nil` takes the equation away.
    mutating func setEquation(at place: Int, in id: Block.ID, to latex: String?) {
        guard let index = blocks.firstIndex(where: { $0.id == id }), blocks[index].text.equation(at: place) != nil else { return }
        blocks[index].text.replace(place..<place + 1, with: RichText(runs: latex.map { [.equation($0)] } ?? []))
        if latex == nil, focus == id, selection.lowerBound > place { putCaret(in: index, at: place) }
    }

    // MARK: Typed shortcuts

    private static let lineShortcuts: [(typed: String, apply: @Sendable (inout Page) -> Void)] = [
        ("# ", { $0.setKind(.title) }),
        ("## ", { $0.setKind(.subtitle) }),
        ("### ", { $0.setKind(.heading) }),
        ("#### ", { $0.setKind(.strong) }),
        ("- ", { $0.setKind(.bullet) }),
        ("> ", { if $0.block.decoration != .focus { $0.toggle(.focus) } }),
        ("```", { $0.setKind(.code) }),
        ("$$", { $0.setKind(.equation) }),
        ("---", { $0.insertSeparator(.regular) }),
        // The system may have made a dash of the first two.
        ("—-", { $0.insertSeparator(.regular) })
    ]

    /// These change a line's style, which the title keeps.
    private static let styleShortcuts: Set = ["## ", "### ", "#### ", "- "]

    /// Turns a shortcut that has just been typed into what it stands for. Returns whether there was one.
    mutating func expandShortcut() -> Bool {
        guard selection.isEmpty, !block.kind.isSource else { return false }
        let caret = selection.lowerBound
        let typed = block.text[0..<caret].marked
        let isAllowed = isInTitle ? !Self.styleShortcuts.contains(typed) : typed != "# "
        if isAllowed, let shortcut = Self.lineShortcuts.first(where: { $0.typed == typed }) {
            delete(0..<caret)
            shortcut.apply(&self)
            return true
        }
        // In inline code, a backtick closes it.
        if caret > 0, let last = block.text[caret - 1..<caret].runs.first, last.text == "`", last.styles.contains(.code) {
            delete(caret - 1..<caret)
            leaveInlineCode()
            return true
        }
        return expandEquation(before: caret) || expandInline(before: caret)
    }

    /// `$x^2$`, as its last `$` is typed.
    private mutating func expandEquation(before caret: Int) -> Bool {
        guard let start = RichText.equation(closedAt: caret - 1, in: Array(block.text[0..<caret].marked.utf16)),
              block.text[start..<caret].runs.allSatisfy({ $0.styles.isDisjoint(with: [.code, .equation]) }) else { return false }
        let after = block.text.styles(before: start + 1)
        block.text.replace(start..<caret, with: RichText(runs: [.equation(block.text[start + 1..<caret - 1].string)]))
        putCaret(in: index, at: start + 1)
        typing = after
        return true
    }

    private static let inlineShortcuts: [(mark: String, style: InlineStyles)] = [("**", .bold), ("*", .italic), ("`", .code)]

    /// `**bold**`, `*italic*` and `` `code` ``, as their last mark is typed.
    private mutating func expandInline(before caret: Int) -> Bool {
        let units = Array(block.text[0..<caret].marked.utf16)
        for (mark, style) in Self.inlineShortcuts {
            let mark = Array(mark.utf16), length = mark.count
            guard units.count > 2 * length, Array(units.suffix(length)) == mark else { continue }
            let end = units.count - length
            // The nearest mark before that isn't part of a longer one.
            guard let start = (0..<end - length).last(where: { place in
                Array(units[place..<place + length]) == mark
                    && (place == 0 || units[place - 1] != mark[0])
                    && units[place + length] != mark[0]
            }) else { continue }
            let inside = start + length..<end
            // In "2 * 3 * 4" and "2*3*4" the marks are only stars.
            guard units[end - 1] != mark[0], !RichText.isSpace(units[inside.lowerBound]), !RichText.isSpace(units[end - 1]),
                  start == 0 || !RichText.isWordUnit(units[start - 1]),
                  block.text[start..<caret].runs.allSatisfy({ !$0.styles.contains(.code) }) else { continue }
            var words = block.text[inside]
            words = RichText(runs: words.runs.map { .init(text: $0.text, styles: $0.styles.union(style)) })
            let after = block.text.styles(before: start).subtracting(style)
            block.text.replace(start..<caret, with: words)
            putCaret(in: index, at: start + words.length)
            typing = after
            return true
        }
        return false
    }
}
