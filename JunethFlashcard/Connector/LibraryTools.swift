import Foundation
import MCP

/// What Claude and the tutor can do with the library. They can't rate a card, change when one is due, or delete anything for good.
struct LibraryTools {
    let store: LibraryStore
    /// Who a card's history says wrote on it.
    var author = CardHistory.Author.claude

    static let mostCardsAtOnce = 100
    /// Cards on a page of a deck, unless Claude asks for another number.
    static let pageLength = 50
    /// A page of a deck stops growing here, as Claude can't take in much more at once.
    static let longestPage = 40_000
    static let mostResults = 50
    /// The latest ones.
    static let mostRatings = 30
    /// Letters in a card's title, which has to fit in the top of the window.
    nonisolated static let longestTitle = 60

    // MARK: Running

    func run(_ call: ToolCall) -> ToolReply {
        do {
            return ToolReply(text: try Self.json(result(of: call)))
        } catch {
            return ToolReply(text: error.localizedDescription, isError: true)
        }
    }

    private func result(of call: ToolCall) throws -> Value {
        let input = ToolInput(call.arguments)
        switch call.tool {
        case "list_decks": return listDecks()
        case "read_deck": return try readDeck(input)
        case "read_card": return try readCard(input)
        case "search_cards": return try searchCards(input)
        case "study_progress": return try studyProgress(input)
        case "create_deck": return try createDeck(input)
        case "create_folder": return try createFolder(input)
        case "add_cards": return try addCards(input)
        case "edit_card": return try editCard(input)
        case "set_titles": return try setTitles(input)
        case "delete_card": return try deleteCard(input)
        case "delete_deck": return try deleteDeck(input)
        case "delete_folder": return try deleteFolder(input)
        default: throw ToolError("There's no tool called \(call.tool).")
        }
    }

    private static func json(_ value: Value) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    // MARK: Reading

    /// Leaves out a card that's only just been made, and has nothing on it yet.
    private func cards(in deck: Deck) -> [Card] { deck.cards.filter { !$0.isBlank } }

    private func listDecks() -> Value {
        func value(_ deck: Deck, in folder: Folder?) -> Value {
            var fields: [String: Value] = ["id": .id(deck.id), "title": .string(deck.title), "cards": .int(cards(in: deck).count)]
            if let folder { fields["folder_id"] = .id(folder.id) }
            return .object(fields)
        }
        let items = store.items(in: nil)
        var decks: [Value] = [], folders: [Value] = []
        for item in items {
            switch item {
            case .deck(let deck): decks.append(value(deck, in: nil))
            case .folder(let folder):
                let inside = store.items(in: folder.id).compactMap { if case .deck(let deck) = $0 { deck } else { nil } }
                folders.append(["id": .id(folder.id), "title": .string(folder.title), "decks": .int(inside.count)])
                decks += inside.map { value($0, in: folder) }
            }
        }
        return ["decks": .array(decks), "folders": .array(folders)]
    }

    private func value(_ card: Card) -> [String: Value] {
        var fields: [String: Value] = [
            "id": .id(card.id), "revision": .int(card.revision),
            "front": CardFormat.value(card.front), "back": CardFormat.value(card.back),
            "study": .object(standing(card))
        ]
        if let name = card.name { fields["title"] = .string(name) }
        return fields
    }

    /// How well the user knows a card.
    private func standing(_ card: Card) -> [String: Value] {
        guard !card.isNew else { return ["never_rated": true] }
        var fields: [String: Value] = [
            "mastery_percent": .int(Int((card.mastery.progress * 100).rounded())), "times_rated": .int(card.reviews.count), "due_on": .day(card.dueOn)
        ]
        if let last = card.reviews.last {
            fields["last_rating"] = .string(last.rating.label)
            fields["last_rated_on"] = .day(last.date)
            if let memory = card.memory {
                let recall = FSRS.recall(after: store.days(since: last.date), of: memory)
                fields["chance_of_remembering_percent"] = .int(Int((recall * 100).rounded()))
            }
        }
        return fields
    }

    private func readDeck(_ input: ToolInput) throws -> Value {
        let deck = try deck(input), cards = cards(in: deck)
        let start = try input.number("offset", in: 0...Int.max) ?? 0
        let count = try input.number("limit", in: 1...Self.mostCardsAtOnce) ?? Self.pageLength
        var page: [Value] = [], length = 0
        for card in cards.dropFirst(start).prefix(count) {
            let value = Value.object(value(card))
            length += try Self.json(value).count
            // Always at least one, or a long card would never be read.
            if length > Self.longestPage, !page.isEmpty { break }
            page.append(value)
        }
        var fields: [String: Value] = [
            "id": .id(deck.id), "title": .string(deck.title), "total": .int(cards.count),
            "offset": .int(start), "cards": .array(page)
        ]
        if start < cards.count, start + page.count < cards.count { fields["next_offset"] = .int(start + page.count) }
        return .object(fields)
    }

    private func readCard(_ input: ToolInput) throws -> Value {
        let (card, deck) = try card(input)
        var fields = value(card)
        fields["deck_id"] = .id(deck.id)
        fields["deck"] = .string(deck.title)
        if store.cardBeingWritten == card.id { fields["being_written"] = true }
        if !card.isNew {
            var study = standing(card)
            study["ratings"] = .array(card.reviews.suffix(Self.mostRatings).map { ["on": .day($0.date), "rating": .string($0.rating.label)] })
            fields["study"] = .object(study)
        }
        return .object(fields)
    }

    private func searchCards(_ input: ToolInput) throws -> Value {
        let text = try input.text("text")
        let decks = input.has("deck_id") ? [try deck(input)] : store.decks
        var results: [Value] = [], total = 0
        func add(_ card: Card, _ deck: Deck, _ place: [String: Value] = [:]) {
            total += 1
            guard results.count < Self.mostResults else { return }
            let fields: [String: Value] = ["card_id": .id(card.id), "deck_id": .id(deck.id), "deck": .string(deck.title), "title": .string(card.title)]
            results.append(.object(fields.merging(place) { $1 }))
        }
        for deck in decks {
            for card in cards(in: deck) {
                var isFound = false
                for side in Card.Side.allCases {
                    let lines = card[side].map(\.text.string)
                    guard let line = lines.first(where: { $0.localizedStandardContains(text) }) else { continue }
                    add(card, deck, ["side": .string(side.rawValue), "line": .string(line.excerpt(around: text, longest: 200, before: 80, after: 80))])
                    isFound = true
                    break
                }
                // Its title isn't written on it.
                if !isFound, card.name?.localizedStandardContains(text) == true { add(card, deck) }
            }
        }
        return ["total": .int(total), "cards": .array(results)]
    }

    private func studyProgress(_ input: ToolInput) throws -> Value {
        let decks = input.has("deck_id") ? [try deck(input)] : store.decks
        let cards = decks.flatMap(cards), ids = Set(cards.map(\.id))
        func progress(of cards: [Card]) -> Double { cards.isEmpty ? 0 : cards.map(\.mastery.progress).reduce(0, +) / Double(cards.count) }
        let forgotten = cards
            .map { card in (card: card, count: card.reviews.count { $0.rating == .again }) }
            .filter { $0.count > 0 }
            .sorted { $0.count > $1.count }
            .prefix(20)
        func percent(_ share: Double) -> Value { .int(Int((share * 100).rounded())) }
        let due = Set(store.dueCards.map(\.id))
        var fields: [String: Value] = [
            "cards": .int(cards.count),
            "never_rated": .int(cards.count(where: \.isNew)),
            "mastery_percent": percent(progress(of: cards)),
            "fully_mastered": .int(cards.count { $0.mastery.progress == 1 }),
            "due_today": .int(due.intersection(ids).count),
            "new_cards_held_back": .int(store.heldBackCards.count { ids.contains($0.id) }),
            "most_forgotten": .array(forgotten.map { card, count in
                [
                    "card_id": .id(card.id), "title": .string(card.title), "deck": .string(store.deck(containing: card.id)?.title ?? ""),
                    "times_rated_again": .int(count), "ratings": .int(card.reviews.count), "mastery_percent": percent(card.mastery.progress)
                ]
            })
        ]
        if input.has("deck_id") {
            fields["deck"] = .string(decks[0].title)
        } else {
            // All of them here, or they'd be asked for one by one.
            fields["decks"] = .array(decks.map { deck in
                let cards = self.cards(in: deck)
                return [
                    "id": .id(deck.id), "title": .string(deck.title), "cards": .int(cards.count), "never_rated": .int(cards.count(where: \.isNew)),
                    "mastery_percent": percent(progress(of: cards)), "due_today": .int(cards.count { due.contains($0.id) })
                ]
            })
            fields["streak_days"] = .int(store.streak)
            fields["study_minutes_today"] = .int(Int((store.studySecondsToday / 60).rounded()))
            fields["new_cards_a_day"] = .string(store.newCardLimit.name)
        }
        return .object(fields)
    }

    // MARK: Making

    private func createDeck(_ input: ToolInput) throws -> Value {
        let title = try input.text("title")
        let folder = input.has("folder_id") ? try folder(input).id : nil
        let isTaken = store.decks.contains { $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame }
        let deck = store.createDeck(title, in: folder)
        return made(deck.id, title, note: isTaken ? "There was already a deck with this name. Now there are two, so go by the ID." : nil)
    }

    private func createFolder(_ input: ToolInput) throws -> Value {
        let title = try input.text("title")
        let isTaken = store.folders.contains { $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame }
        return made(store.createFolder(title).id, title, note: isTaken ? "There was already a folder with this name. Now there are two, so go by the ID." : nil)
    }

    private func made(_ id: UUID, _ title: String, note: String?) -> Value {
        var fields: [String: Value] = ["id": .id(id), "title": .string(title)]
        if let note { fields["note"] = .string(note) }
        return .object(fields)
    }

    private func addCards(_ input: ToolInput) throws -> Value {
        let deck = try deck(input)
        guard let cards = input["cards"]?.arrayValue, !cards.isEmpty else { throw ToolError("cards must be a list with at least one card.") }
        guard cards.count <= Self.mostCardsAtOnce else {
            throw ToolError("That's \(cards.count) cards, and up to \(Self.mostCardsAtOnce) can be added at once. None were added.")
        }
        // All of them are read before any is added.
        let new = try cards.enumerated().map { index, card in
            do {
                guard let fields = card.objectValue else { throw ToolError("It must be an object with a front and a back.") }
                if let extra = fields.keys.sorted().first(where: { !["title", "front", "back"].contains($0) }) {
                    throw ToolError("It has \"\(extra)\", which isn't known. A card has a title, a front and a back.")
                }
                guard let front = fields["front"] else { throw ToolError("It has no front.") }
                let text = CardText(
                    front: try self.front(front),
                    back: try fields["back"].map { try blocks($0, "back") } ?? [Block(.title)]
                )
                return (text: text, title: fields["title"]?.isNull == false ? try title(ToolInput(fields)) : nil)
            } catch {
                throw ToolError("Card \(index + 1) is wrong, so none were added. \(error.localizedDescription)")
            }
        }
        let ids = store.addCards(new.map(\.text), names: new.map(\.title), toDeck: deck.id, by: author)
        return ["added": .int(ids.count), "card_ids": .array(ids.map(Value.id))]
    }

    private func blocks(_ value: Value, _ side: String) throws -> [Block] {
        try CardFormat.blocks(value, side, picture: store.picture)
    }

    private func front(_ value: Value) throws -> [Block] {
        let blocks = try blocks(value, "front")
        guard !blocks.isBlank else { throw ToolError("The front has nothing on it.") }
        return blocks
    }

    // MARK: Changing

    private func editCard(_ input: ToolInput) throws -> Value {
        let (card, _) = try card(input)
        guard input.has("front") || input.has("back") else { throw ToolError("Give a new front, a new back or both.") }
        guard let revision = try input.number("revision", in: 0...Int.max) else {
            throw ToolError("Give the revision that came with the card when you read it.")
        }
        try checkNotBeingWritten([card.id], "This card")
        guard revision == card.revision else {
            throw ToolError("This card has changed since you read it: it's at revision \(card.revision), not \(revision). Read it again, then edit what it says now.")
        }
        var text = card.text
        if let front = input["front"] { text.front = try self.front(front).matched(to: card.front) }
        if let back = input["back"] { text.back = try blocks(back, "back").matched(to: card.back) }
        store.write(text, of: card.id, by: author)
        let new = store.card(card.id)?.revision ?? card.revision
        return ["id": .id(card.id), "revision": .int(new), "changed": .bool(new != card.revision)]
    }

    /// Titles aren't part of what's written on a card, so they need no revision, and can change while the user writes on it.
    private func setTitles(_ input: ToolInput) throws -> Value {
        guard let list = input["titles"]?.arrayValue, !list.isEmpty else { throw ToolError("titles must be a list with at least one title.") }
        guard list.count <= Self.mostCardsAtOnce else {
            throw ToolError("That's \(list.count) titles, and up to \(Self.mostCardsAtOnce) can be set at once. None were set.")
        }
        // All of them are read before any is set.
        let names = try list.enumerated().map { index, item in
            do {
                guard let fields = item.objectValue else { throw ToolError("It must be an object with a card_id and a title.") }
                let input = ToolInput(fields)
                return (try card(input).0.id, try title(input))
            } catch {
                throw ToolError("Title \(index + 1) is wrong, so none were set. \(error.localizedDescription)")
            }
        }
        store.setNames(Dictionary(names) { $1 })
        return ["titled": .int(Set(names.map(\.0)).count)]
    }

    private func title(_ input: ToolInput) throws -> String {
        let title = try input.text("title")
        guard title.count <= Self.longestTitle else { throw ToolError("The title has \(title.count) letters, and \(Self.longestTitle) is the most.") }
        return title
    }

    private func deleteCard(_ input: ToolInput) throws -> Value {
        let (card, _) = try card(input)
        try checkNotBeingWritten([card.id], "This card")
        store.deleteCard(card.id)
        return deleted(card.title)
    }

    private func deleteDeck(_ input: ToolInput) throws -> Value {
        let deck = try deck(input)
        try checkNotBeingWritten(deck.cards.map(\.id), "A card in this deck")
        store.delete(deck.id)
        return deleted(deck.title)
    }

    private func deleteFolder(_ input: ToolInput) throws -> Value {
        let folder = try folder(input), decks = store.decks(in: folder)
        try checkNotBeingWritten(decks.flatMap(\.cards).map(\.id), "A card in this folder")
        store.delete(folder.id)
        return deleted(folder.title, decks: decks.count)
    }

    private func deleted(_ title: String, decks: Int? = nil) -> Value {
        var fields: [String: Value] = [
            "deleted": .string(title),
            "note": .string("It's in Recently deleted, where the user can restore it for \(BinnedItem.daysKept) days.")
        ]
        if let decks { fields["decks_deleted_with_it"] = .int(decks) }
        return .object(fields)
    }

    /// The user's typing always comes first.
    private func checkNotBeingWritten(_ ids: [Card.ID], _ what: String) throws {
        guard let writing = store.cardBeingWritten, ids.contains(writing) else { return }
        throw ToolError("\(what) is being written on in the app right now, so nothing was changed. Try again later, or ask the user to finish editing it.")
    }

    // MARK: Finding

    private func deck(_ input: ToolInput) throws -> Deck {
        let id = try input.id("deck_id")
        if let deck = store.deck(id) { return deck }
        let isBinned = store.binnedItems.contains { item in
            if case .card = item.content { false } else { item.decks.contains { $0.id == id } }
        }
        throw missing("deck", isBinned)
    }

    private func folder(_ input: ToolInput) throws -> Folder {
        let id = try input.id("folder_id")
        if let folder = store.folders.first(where: { $0.id == id }) { return folder }
        throw missing("folder", store.binnedItems.contains { if case .folder(let folder, _) = $0.content { folder.id == id } else { false } })
    }

    private func card(_ input: ToolInput) throws -> (Card, Deck) {
        let id = try input.id("card_id")
        if let deck = store.deck(containing: id), let card = store.card(id) { return (card, deck) }
        throw missing("card", store.binnedItems.contains { $0.cards.contains { $0.id == id } })
    }

    private func missing(_ what: String, _ isBinned: Bool) -> ToolError {
        ToolError(isBinned
            ? "This \(what) was deleted. It's in Recently deleted, where only the user can restore it."
            : "There's no \(what) with this ID. Use list_decks, read_deck or search_cards to find the right one.")
    }
}

/// The arguments of a call.
private struct ToolInput {
    private let arguments: [String: Value]

    init(_ arguments: [String: Value]) { self.arguments = arguments.filter { !$0.value.isNull } }

    subscript(name: String) -> Value? { arguments[name] }

    func has(_ name: String) -> Bool { arguments[name] != nil }

    func text(_ name: String) throws -> String {
        let text = arguments[name]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { throw ToolError("\(name) must be some text.") }
        return text
    }

    func id(_ name: String) throws -> UUID {
        guard let value = arguments[name] else { throw ToolError("Give the \(name).") }
        guard let id = value.stringValue.flatMap(UUID.init) else { throw ToolError("\(name) isn't an ID. Go by the IDs that the other tools give, never by a name.") }
        return id
    }

    func number(_ name: String, in range: ClosedRange<Int>) throws -> Int? {
        guard let value = arguments[name] else { return nil }
        guard let number = value.intValue, range.contains(number) else {
            throw ToolError(range.upperBound == .max ? "\(name) must be a whole number, \(range.lowerBound) or more." : "\(name) must be a whole number from \(range.lowerBound) to \(range.upperBound).")
        }
        return number
    }
}

private nonisolated extension Value {
    static func id(_ id: UUID) -> Value { .string(id.uuidString) }
    static func day(_ date: Date) -> Value { .string(date.formatted(.iso8601.year().month().day())) }
}
