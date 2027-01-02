import Foundation

/// One thing that the tutor has changed in the library, with what's needed to put it back.
nonisolated enum LibraryChange: Codable, Hashable, Sendable {
    /// What a tool can change about a card.
    struct Written: Codable, Hashable, Sendable {
        var text: CardText
        var name: String?
        var prerequisites: [Prerequisite]?

        init(_ card: Card) { (text, name, prerequisites) = (card.text, card.name, card.prerequisites) }

        func isSame(as other: Written) -> Bool { text.isSame(as: other.text) && name == other.name && prerequisites == other.prerequisites }

        var title: String {
            let words = name ?? text.front.firstLine.map { $0.hasEquation ? $0.spoken : $0.string } ?? ""
            return words.isEmpty ? "Untitled card" : words
        }
    }

    case madeCard(Card.ID, Written)
    case editedCard(Card.ID, from: Written, to: Written)
    case madeDeck(Deck.ID, title: String)
    case madeFolder(Folder.ID, title: String)
    /// A card, a deck or a folder. It goes by its ID in the bin.
    case deleted(BinnedItem.ID, title: String)
    /// What's known about a topic in the memory bank. `nil` if it wasn't there before, or isn't after.
    case noted(Topic.ID, name: String, from: Topic?, to: Topic?)

    /// Whether it's only about what the learner knows. The chat never says that the tutor noted that, which it often does.
    var isOnTheSide: Bool {
        switch self {
        case .noted: true
        case .editedCard(_, let from, let to): from.text.isSame(as: to.text) && from.name == to.name
        case .madeCard, .madeDeck, .madeFolder, .deleted: false
        }
    }

    /// Everything that's different in one library from how it was.
    static func between(_ old: Library, _ new: Library) -> [LibraryChange] {
        guard old != new else { return [] }
        var changes: [LibraryChange] = []
        let folders = Set(old.folders.map(\.id)), binned = Set(old.bin.map(\.id))
        for folder in new.folders where !folders.contains(folder.id) { changes.append(.madeFolder(folder.id, title: folder.title)) }
        let decks = Dictionary(old.decks.map { ($0.id, $0) }) { $1 }
        for deck in new.decks {
            let before = decks[deck.id]
            if before == nil { changes.append(.madeDeck(deck.id, title: deck.title)) }
            guard before?.cards != deck.cards else { continue }
            let cards = Dictionary((before?.cards ?? []).map { ($0.id, $0) }) { $1 }
            for card in deck.cards {
                let now = Written(card)
                guard let then = cards[card.id].map(Written.init) else {
                    changes.append(.madeCard(card.id, now))
                    continue
                }
                if !then.isSame(as: now) { changes.append(.editedCard(card.id, from: then, to: now)) }
            }
        }
        for item in new.bin where !binned.contains(item.id) { changes.append(.deleted(item.id, title: item.title)) }
        if old.topics != new.topics {
            let before = Dictionary(old.topics.map { ($0.id, $0) }) { $1 }, after = Dictionary(new.topics.map { ($0.id, $0) }) { $1 }
            for topic in old.topics where after[topic.id] == nil { changes.append(.noted(topic.id, name: topic.name, from: topic, to: nil)) }
            for topic in new.topics where before[topic.id] != topic { changes.append(.noted(topic.id, name: topic.name, from: before[topic.id], to: topic)) }
        }
        return changes
    }

    /// The same in as few changes as it takes, one for each thing. What the learner wrote in between stays what it goes back to.
    static func combined(_ changes: [LibraryChange]) -> [LibraryChange] {
        var all: [LibraryChange] = []
        for change in changes {
            switch change {
            case .editedCard(let id, let from, let to):
                // A card that it made itself, and went on writing.
                if let index = all.firstIndex(where: { if case .madeCard(id, let made) = $0 { made.text.isSame(as: from.text) } else { false } }) {
                    all[index] = .madeCard(id, to)
                } else if let index = all.firstIndex(where: { if case .editedCard(id, _, _) = $0 { true } else { false } }), case .editedCard(_, var first, let last) = all[index] {
                    if !last.text.isSame(as: from.text) { first.text = from.text }
                    if last.name != from.name { first.name = from.name }
                    if last.prerequisites != from.prerequisites { first.prerequisites = from.prerequisites }
                    all[index] = .editedCard(id, from: first, to: to)
                } else {
                    all.append(change)
                }
            case .noted(let id, let name, let from, let to):
                if let index = all.firstIndex(where: { if case .noted(id, _, _, _) = $0 { true } else { false } }), case .noted(_, _, let first, let last) = all[index] {
                    all[index] = .noted(id, name: name, from: last == from ? first : from, to: to)
                } else {
                    all.append(change)
                }
            case .madeCard, .madeDeck, .madeFolder, .deleted: all.append(change)
            }
        }
        return all
    }
}

// MARK: - In words

nonisolated extension [LibraryChange] {
    /// What was done, for the learner to decide whether to undo it. They should be `combined`.
    var summary: [TutorChat.Note] {
        var made = 0, edited = 0, titled = 0, needs = 0, topics = 0
        var others: [TutorChat.Note] = []
        for change in self {
            switch change {
            case .madeCard: made += 1
            case .editedCard(_, let from, let to):
                if !from.text.isSame(as: to.text) { edited += 1 } else if from.name != to.name { titled += 1 } else { needs += 1 }
            case .madeDeck(_, let title): others.append(.init(symbol: "square.stack", text: "Made the deck “\(title)”"))
            case .madeFolder(_, let title): others.append(.init(symbol: "folder", text: "Made the folder “\(title)”"))
            case .deleted(_, let title): others.append(.init(symbol: "trash", text: "Deleted “\(title)”"))
            case .noted: topics += 1
            }
        }
        var notes: [TutorChat.Note] = []
        if made > 0 { notes.append(.init(symbol: "plus", text: "Made \(counted(made, "card"))")) }
        if edited > 0 { notes.append(.init(symbol: "pencil", text: "Edited \(counted(edited, "card"))")) }
        if titled > 0 { notes.append(.init(symbol: "character.cursor.ibeam", text: "Gave \(counted(titled, "card")) another title")) }
        notes += others
        if needs > 0 { notes.append(.init(symbol: "list.bullet", text: "Changed what to know before \(counted(needs, "card"))")) }
        if topics > 0 { notes.append(.init(symbol: "brain", text: "Noted what you know about \(counted(topics, "topic"))")) }
        return notes
    }
}

nonisolated extension LibraryChange {
    /// For the tutor, which goes by IDs.
    var line: String {
        switch self {
        case .madeCard(let id, let card): "You made the card \"\(card.title)\" (\(id.uuidString))."
        case .editedCard(let id, _, let card): "You changed the card \"\(card.title)\" (\(id.uuidString))."
        case .madeDeck(let id, let title): "You made the deck \"\(title)\" (\(id.uuidString))."
        case .madeFolder(let id, let title): "You made the folder \"\(title)\" (\(id.uuidString))."
        case .deleted(_, let title): "You deleted \"\(title)\"."
        case .noted(let id, let name, _, _): "You recorded what they know about the topic \"\(name)\" (\(id.uuidString))."
        }
    }
}
