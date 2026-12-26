import Foundation

/// A card with the text that was searched for on it.
nonisolated struct CardMatch: Identifiable, Hashable, Sendable {
    let card: Card
    let deck: Deck
    /// The first line with the text in it. `nil` if the card's title has it.
    let line: String?

    var id: Card.ID { card.id }
}

/// What a search on the home screen finds.
nonisolated struct SearchMatches: Hashable, Sendable {
    /// Decks and folders with the text in their name.
    var items: [LibraryItem] = []
    var cards: [CardMatch] = []

    var isEmpty: Bool { items.isEmpty && cards.isEmpty }
}

extension LibraryStore {
    /// Looks through every deck, in folders or not, in the order they're shown.
    func matches(for text: String) -> SearchMatches {
        let all = items(in: nil).flatMap { $0.isFolder ? [$0] + items(in: $0.id) : [$0] }
        var matches = SearchMatches(items: all.filter { $0.title.localizedStandardContains(text) })
        for case .deck(let deck) in all {
            for card in deck.cards {
                let lines = Card.Side.allCases.lazy.flatMap { card[$0] }.flatMap { $0.text.string.split(whereSeparator: \.isNewline) }
                guard let line = lines.first(where: { $0.localizedStandardContains(text) }) else {
                    // Its name isn't written on it.
                    if card.name?.localizedStandardContains(text) == true { matches.cards.append(CardMatch(card: card, deck: deck, line: nil)) }
                    continue
                }
                let isInTitle = card.title.localizedStandardContains(text)
                matches.cards.append(CardMatch(card: card, deck: deck, line: isInTitle ? nil : String(line)))
            }
        }
        return matches
    }
}

nonisolated extension String {
    /// The part of a line longer than `longest` around the text that was searched for in it.
    func excerpt(around text: String, longest: Int, before: Int, after: Int) -> String {
        guard count > longest, let match = localizedStandardRange(of: text) else { return self }
        let start = index(match.lowerBound, offsetBy: -before, limitedBy: startIndex) ?? startIndex
        let end = index(match.upperBound, offsetBy: after, limitedBy: endIndex) ?? endIndex
        return (start > startIndex ? "…" : "") + self[start..<end] + (end < endIndex ? "…" : "")
    }
}
