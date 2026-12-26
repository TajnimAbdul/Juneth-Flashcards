import Foundation

/// How a block differs from the version before.
nonisolated enum BlockMark: Hashable, Sendable {
    case added, removed
    /// The same words as another kind of block, or with another decoration.
    case restyled
}

/// A side of a card with what changed marked on it. What was taken out is still there, struck through.
nonisolated struct MarkedPage: Hashable, Sendable {
    private(set) var blocks: [Block]
    private(set) var marks: [Block.ID: BlockMark] = [:]

    /// - Parameter old: `nil` leaves everything unmarked.
    init(_ new: [Block], since previous: [Block]?) {
        guard let previous, !(previous.isBlank && new.isBlank) else {
            blocks = new
            return
        }
        // An empty title says nothing about what changed.
        let old = previous.isBlank ? [] : previous
        let before = Dictionary(old.map { ($0.id, $0) }) { first, _ in first }
        blocks = []
        for block in new {
            guard let last = before[block.id] else {
                blocks.append(block.marked([.washed, .underlined]))
                marks[block.id] = .added
                continue
            }
            // Half of one version's LaTeX and half of the other's can't be drawn, so both are shown whole.
            if block.kind == .equation || last.kind == .equation, block.kind != last.kind || block.text != last.text {
                var gone = last.marked(.removed)
                gone.id = UUID()
                blocks += [gone, block.marked([.washed, .underlined])]
                marks[gone.id] = .removed
                marks[block.id] = .added
                continue
            }
            var marked = block
            marked.text = Self.compare(last.text, block.text)
            if BlockChange.Style(last) != .init(block) {
                marked = marked.marked(.washed)
                marks[block.id] = .restyled
            }
            blocks.append(marked)
        }
        // Each block that's gone stays under the one it was under.
        let kept = Set(new.map(\.id))
        for (index, block) in old.enumerated() where !kept.contains(block.id) {
            let above = index == 0 ? nil : blocks.firstIndex { $0.id == old[index - 1].id }
            blocks.insert(block.marked(.removed), at: above.map { $0 + 1 } ?? 0)
            marks[block.id] = .removed
        }
    }

    // MARK: Text

    /// A word, a space, a sign or an equation, with its styles.
    private struct Token: Hashable {
        var text: String
        var styles: InlineStyles
        var isSpace: Bool { !styles.contains(.equation) && text.allSatisfy(\.isWhitespace) }
    }

    private static func tokens(_ text: RichText) -> [Token] {
        text.runs.flatMap { run in
            if run.isEquation { return [Token(text: run.text, styles: run.styles)] }
            var tokens: [Token] = [], isInWord = false
            for letter in run.text {
                let isWord = letter.isLetter || letter.isNumber
                if isWord, isInWord { tokens[tokens.count - 1].text.append(letter) } else { tokens.append(Token(text: String(letter), styles: run.styles)) }
                isInWord = isWord
            }
            return tokens
        }
    }

    /// The new text with what's been added marked, and what's been taken out put back in and marked too.
    static func compare(_ old: RichText, _ new: RichText) -> RichText {
        guard old != new else { return new }
        let before = tokens(old), after = tokens(new)
        var removed = Set<Int>(), added = Set<Int>()
        for change in after.difference(from: before, by: { $0.text == $1.text && $0.styles.contains(.equation) == $1.styles.contains(.equation) }) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): added.insert(offset)
            }
        }
        var runs: [RichText.Run] = [], gone: [Token] = [], fresh: [Token] = []
        func put(_ tokens: [Token], _ marks: InlineStyles) {
            runs += tokens.map { .init(text: $0.text, styles: $0.styles.union(marks)) }
        }
        func finishChange() {
            put(gone, .removed)
            put(fresh, [.washed, .underlined])
            (gone, fresh) = ([], [])
        }
        var i = 0, j = 0
        while i < before.count || j < after.count {
            if removed.contains(i) {
                gone.append(before[i])
                i += 1
            } else if added.contains(j) {
                fresh.append(after[j])
                j += 1
            } else {
                // A space between two changed words goes along with them, or every other word would be marked by itself.
                if after[j].isSpace, !gone.isEmpty, !fresh.isEmpty, removed.contains(i + 1), added.contains(j + 1) {
                    gone.append(before[i])
                    fresh.append(after[j])
                } else {
                    finishChange()
                    put([after[j]], before[i].styles == after[j].styles ? [] : .washed)
                }
                i += 1
                j += 1
            }
        }
        finishChange()
        return RichText(runs: runs)
    }
}

private nonisolated extension Block {
    func marked(_ marks: InlineStyles) -> Block {
        var block = self
        block.text = RichText(runs: text.runs.map { run in
            // What's been taken out isn't part of the block any more, so it isn't washed along with it.
            .init(text: run.text, styles: run.styles.contains(.removed) ? run.styles : run.styles.union(marks))
        })
        return block
    }
}

/// An old version shown on the card in place of what's written there now.
nonisolated struct VersionPreview: Hashable, Sendable {
    let version: CardHistory.Entry
    let front: MarkedPage
    let back: MarkedPage

    init(_ version: CardHistory.Entry) {
        self.version = version
        front = MarkedPage(version.text.front, since: version.previous?.front)
        back = MarkedPage(version.text.back, since: version.previous?.back)
    }

    subscript(side: Card.Side) -> MarkedPage { side == .front ? front : back }
}
