import Foundation

/// What's written on a card: both sides, without anything about how it's studied.
nonisolated struct CardText: Codable, Hashable, Sendable {
    var front = [Block(.title)]
    var back = [Block(.title)]

    subscript(side: Card.Side) -> [Block] {
        get { side == .front ? front : back }
        set { if side == .front { front = newValue } else { back = newValue } }
    }

    var isBlank: Bool { front.isBlank && back.isBlank }

    /// How many letters there are on both sides.
    var length: Int { (front + back).reduce(0) { $0 + $1.text.length } }

    /// Whether both say the same, even if it's in other blocks. All blank sides do.
    func isSame(as other: CardText) -> Bool { Card.Side.allCases.allSatisfy { isSame(as: other, on: $0) } }

    func isSame(as other: CardText, on side: Card.Side) -> Bool {
        let mine = self[side], theirs = other[side]
        if mine.isBlank && theirs.isBlank { return true }
        return mine.count == theirs.count && zip(mine, theirs).allSatisfy { BlockChange.Style($0) == .init($1) && $0.text == $1.text }
    }
}

nonisolated extension Card {
    var text: CardText {
        get { CardText(front: front, back: back) }
        // A blank side that's set again would get another blank line.
        set { for side in Side.allCases where self[side] != newValue[side] { self[side] = newValue[side] } }
    }
}

// MARK: - Changes

/// One small change to a side of a card. Blocks go by their ID.
nonisolated enum BlockChange: Codable, Hashable, Sendable {
    struct Style: Codable, Hashable, Sendable {
        var kind: Block.Kind
        var level: Int
        var decoration: Block.Decoration?
        var weight: Block.Weight?
        var picture: Picture?
        var video: Video?

        init(_ block: Block) {
            (kind, level, decoration, weight) = (block.kind, block.level, block.decoration, block.weight)
            (picture, video) = (block.picture, block.video)
        }
    }

    case add(Block, at: Int)
    case remove(Block.ID)
    /// `to` is counted without the block.
    case move(Block.ID, to: Int)
    case restyle(Block.ID, Style)
    /// Puts other text in place of a stretch, counted in UTF-16 units as in `RichText`.
    case retype(Block.ID, at: Int, removing: Int, inserting: RichText)

    /// Returns `false` if the change doesn't fit these blocks.
    func apply(to blocks: inout [Block]) -> Bool {
        func place(_ id: Block.ID) -> Int? { blocks.firstIndex { $0.id == id } }
        switch self {
        case .add(let block, let index):
            guard (0...blocks.count).contains(index), place(block.id) == nil else { return false }
            blocks.insert(block, at: index)
        case .remove(let id):
            guard let old = place(id) else { return false }
            blocks.remove(at: old)
        case .move(let id, let index):
            guard let old = place(id), blocks.indices.contains(index) else { return false }
            blocks.insert(blocks.remove(at: old), at: index)
        case .restyle(let id, let style):
            guard let old = place(id) else { return false }
            (blocks[old].kind, blocks[old].level) = (style.kind, style.level)
            (blocks[old].decoration, blocks[old].weight) = (style.decoration, style.weight)
            (blocks[old].picture, blocks[old].video) = (style.picture, style.video)
        case .retype(let id, let start, let count, let text):
            guard let old = place(id), start >= 0, count >= 0, start + count <= blocks[old].text.length else { return false }
            blocks[old].text.replace(start..<start + count, with: text)
        }
        return true
    }

    /// The changes that turn one list of blocks into another.
    static func between(_ old: [Block], _ new: [Block]) -> [BlockChange] {
        guard old != new else { return [] }
        let changes = steps(from: old, to: new)
        var check = old
        if changes.allSatisfy({ $0.apply(to: &check) }), check == new { return changes }
        // Never expected, but the log must always lead to the right text.
        return old.map { .remove($0.id) } + new.enumerated().map { .add($1, at: $0) }
    }

    private static func steps(from old: [Block], to new: [Block]) -> [BlockChange] {
        let newIDs = Set(new.map(\.id)), before = Dictionary(old.map { ($0.id, $0) }) { first, _ in first }
        var changes = old.filter { !newIDs.contains($0.id) }.map { BlockChange.remove($0.id) }

        // The longest run of blocks still in order stays put, and each of the others goes after the one it follows.
        var order = old.map(\.id).filter(newIDs.contains)
        let kept = new.map(\.id).filter { before[$0] != nil }
        let settled = inOrder(kept, as: order)
        for (index, id) in kept.enumerated() where !settled.contains(id) {
            guard let from = order.firstIndex(of: id) else { continue }
            order.remove(at: from)
            let to = index == 0 ? 0 : (order.firstIndex(of: kept[index - 1]) ?? -1) + 1
            order.insert(id, at: to)
            changes.append(.move(id, to: to))
        }

        for (index, block) in new.enumerated() {
            guard let old = before[block.id] else {
                changes.append(.add(block, at: index))
                continue
            }
            if Style(old) != Style(block) { changes.append(.restyle(block.id, Style(block))) }
            if let change = retyping(old, as: block) { changes.append(change) }
        }
        return changes
    }

    /// The most of `ids` that are already in the order they have in `order`.
    private static func inOrder(_ ids: [Block.ID], as order: [Block.ID]) -> Set<Block.ID> {
        let places = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        var best: [[Block.ID]] = []
        for (index, id) in ids.enumerated() {
            let longest = (0..<index).filter { places[ids[$0], default: 0] < places[id, default: 0] }.map { best[$0] }.max { $0.count < $1.count }
            best.append((longest ?? []) + [id])
        }
        return Set(best.max { $0.count < $1.count } ?? [])
    }

    private static func retyping(_ old: Block, as new: Block) -> BlockChange? {
        guard old.text != new.text else { return nil }
        // An equation is one letter, as it can only change as a whole.
        func letters(_ text: RichText) -> [RichText.Run] {
            text.runs.flatMap { run in
                run.isEquation ? [run] : run.text.unicodeScalars.map { .init(text: String($0), styles: run.styles) }
            }
        }
        func width(_ letters: ArraySlice<RichText.Run>) -> Int { letters.reduce(0) { $0 + $1.length } }

        let from = letters(old.text), to = letters(new.text)
        let start = zip(from, to).prefix { $0 == $1 }.count
        let end = zip(from[start...].reversed(), to[start...].reversed()).prefix { $0 == $1 }.count
        let place = width(from[..<start])
        return .retype(
            old.id, at: place, removing: width(from[start..<from.count - end]),
            inserting: new.text[place..<place + width(to[start..<to.count - end])]
        )
    }
}

nonisolated struct CardChange: Codable, Hashable, Sendable {
    var side: Card.Side
    var change: BlockChange

    static func between(_ old: CardText, _ new: CardText) -> [CardChange] {
        Card.Side.allCases.flatMap { side in BlockChange.between(old[side], new[side]).map { CardChange(side: side, change: $0) } }
    }
}

nonisolated extension CardText {
    /// `nil` if a change doesn't fit, which means the history is damaged.
    func applying(_ changes: [CardChange]) -> CardText? {
        var text = self
        return changes.allSatisfy { $0.change.apply(to: &text[$0.side]) } ? text : nil
    }
}

// MARK: - Versions

/// Everything that's been written on a card, as a log of changes. Any version is found by replaying them.
nonisolated struct CardHistory: Codable, Hashable, Sendable {
    enum Author: String, Codable, Sendable { case you, claude, tutor }

    /// The version that another was restored from.
    struct Origin: Codable, Hashable, Sendable {
        var id: UUID
        var date: Date
    }

    struct Version: Codable, Identifiable, Hashable, Sendable {
        var id = UUID()
        var start: Date
        var end: Date
        var author: Author
        var restoredFrom: Origin?
        /// The whole card as it was before these edits, so that there's never much to replay. The oldest version has
        /// one, and so does every tenth after it.
        var checkpoint: CardText?
        /// One list of changes for each time the card was saved. A version that only says what was already on the
        /// card has none.
        var edits: [[CardChange]] = []
    }

    static let mostVersions = 50
    static let checkpointSpacing = 10
    /// Writing again within this many seconds carries on with the same version.
    static let pause: TimeInterval = 600

    private(set) var versions: [Version] = []

    // MARK: Replaying

    /// What the card said before a version.
    private func text(before index: Int) -> CardText? {
        versions[index].checkpoint ?? (index > 0 ? text(at: index - 1) : nil)
    }

    private func text(at index: Int) -> CardText? {
        guard let first = versions[...index].lastIndex(where: { $0.checkpoint != nil }) else { return nil }
        return versions[first...index].lazy.flatMap(\.edits).reduce(versions[first].checkpoint) { $0?.applying($1) }
    }

    /// What the last version says. `nil` if there are none.
    var current: CardText? { versions.isEmpty ? nil : text(at: versions.count - 1) }

    /// False if any version can't be replayed.
    var isIntact: Bool { versions.indices.allSatisfy { text(before: $0) != nil && text(at: $0) != nil } }

    /// The most that was on the card lately, to be kept when it's been cleared. Clearing it can take a few saves, so
    /// the last one that wasn't blank may only have had a letter left.
    var lastWriting: CardText? {
        for index in versions.indices.reversed() {
            guard var text = text(before: index) else { return nil }
            var texts = [text]
            for edit in versions[index].edits {
                guard let next = text.applying(edit) else { return nil }
                text = next
                texts.append(text)
            }
            let written = texts.reversed().filter { !$0.isBlank }
            if let most = written.map(\.length).max() { return written.first { $0.length == most } }
        }
        return nil
    }

    // MARK: Recording

    /// Adds a change to the log. The card is always right: if the log doesn't lead to `old`, as after a crash or for
    /// a card from before there were histories, it carries on from there.
    ///
    /// - Parameter earliest: How far back `old` is known to go, for a card with no history yet.
    mutating func record(
        from old: CardText, to new: CardText, by author: Author, at now: Date,
        restoring origin: Origin? = nil, earliest: Date
    ) {
        let base = catchUp(with: old, at: now, earliest: earliest)
        let changes = CardChange.between(base, new)
        guard !changes.isEmpty else { return }

        if origin == nil, author == .you, let last = versions.last, last.author == .you, last.restoredFrom == nil,
           !last.edits.isEmpty, abs(now.timeIntervalSince(last.end)) < Self.pause {
            let index = versions.count - 1
            versions[index].edits.append(changes)
            versions[index].end = now
            // It all came to nothing. One that cleared the card stays, as `lastWriting` needs it.
            if !new.isBlank, text(before: index)?.isSame(as: new) == true { versions.removeLast() }
        } else {
            let version = Version(start: now, end: now, author: author, restoredFrom: origin, edits: [changes])
            append(version, after: base)
        }
    }

    /// Adds what's on the card, if the log doesn't lead there. Returns where it does lead, which can have other blank
    /// lines in place of the card's.
    @discardableResult
    mutating func catchUp(with text: CardText, at now: Date, earliest: Date) -> CardText {
        if let current, current.isSame(as: text) { return current }
        guard !versions.isEmpty || !text.isBlank else { return text }
        let date = versions.isEmpty ? min(earliest, now) : now
        append(Version(start: date, end: date, author: .you, checkpoint: text))
        return text
    }

    private mutating func append(_ version: Version, after text: CardText? = nil) {
        var version = version
        let last = versions.lastIndex { $0.checkpoint != nil }
        if version.checkpoint == nil, last.map({ versions.count - $0 >= Self.checkpointSpacing }) ?? true { version.checkpoint = text }
        versions.append(version)
        while versions.count > Self.mostVersions {
            versions[1].checkpoint = self.text(before: 1)
            versions.removeFirst()
        }
    }

    // MARK: Showing

    /// A version as it's listed, with what it says in full.
    struct Entry: Identifiable, Hashable, Sendable {
        let id: UUID
        let date: Date
        let author: Author
        let restoredFrom: Origin?
        let text: CardText
        /// What the card said before it. `nil` for the oldest one.
        let previous: CardText?
        let isCurrent: Bool

        /// The sides it changed. For the oldest one, those with something on them.
        var sides: [Card.Side] {
            Card.Side.allCases.filter { !(previous ?? CardText()).isSame(as: text, on: $0) }
        }
    }

    /// Newest first, without any that left the card blank.
    var entries: [Entry] {
        var entries: [Entry] = []
        var text = CardText()
        for (index, version) in versions.enumerated() {
            let previous = version.checkpoint ?? text
            guard let next = version.edits.reduce(Optional(previous), { $0?.applying($1) }) else { return entries.reversed() }
            text = next
            guard !text.isBlank else { continue }
            entries.append(Entry(
                id: version.id, date: version.end, author: version.author, restoredFrom: version.restoredFrom,
                text: text, previous: entries.isEmpty ? nil : previous, isCurrent: index == versions.count - 1
            ))
        }
        return entries.reversed()
    }
}
