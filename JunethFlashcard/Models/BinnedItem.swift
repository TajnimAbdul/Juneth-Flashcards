import Foundation

/// Something that was deleted, kept for a while in case it's wanted back.
nonisolated struct BinnedItem: Codable, Identifiable, Hashable, Sendable {
    enum Content: Codable, Hashable, Sendable {
        case deck(Deck)
        case folder(Folder, decks: [Deck])
        /// The deck it was in comes along without its cards, as that may be gone too by the time it's wanted.
        case card(Card, deck: Deck)
    }

    static let daysKept = 30

    var id = UUID()
    var content: Content
    var deletedOn: Date
    /// Where it was among the decks and folders, or in its deck for a card.
    var place: Int

    var title: String {
        switch content {
        case .deck(let deck): deck.title
        case .folder(let folder, _): folder.title
        case .card(let card, _): card.title
        }
    }

    var cards: [Card] {
        if case .card(let card, _) = content { [card] } else { decks.flatMap(\.cards) }
    }

    mutating func updateCards(_ change: (inout Card) -> Void) {
        func update(_ deck: Deck) -> Deck {
            var deck = deck
            for index in deck.cards.indices { change(&deck.cards[index]) }
            return deck
        }
        switch content {
        case .deck(let deck): content = .deck(update(deck))
        case .folder(let folder, let decks): content = .folder(folder, decks: decks.map(update))
        case .card(var card, let deck):
            change(&card)
            content = .card(card, deck: deck)
        }
    }

    /// The decks whose looks it's shown in.
    var decks: [Deck] {
        switch content {
        case .deck(let deck), .card(_, let deck): [deck]
        case .folder(_, let decks): decks
        }
    }
}

nonisolated extension Folder {
    /// Stands for the bin on the home screen. It isn't one of the learner's folders, and is never saved.
    static let recentlyDeleted = Folder(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000B1")!, title: "Recently Deleted")
}
