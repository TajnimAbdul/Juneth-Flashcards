import Foundation
import Observation

enum Rating: Int, CaseIterable, Identifiable {
    case again = -1, hard, good, easy

    var id: Self { self }

    var label: String {
        switch self {
        case .again: "Again"
        case .hard: "Hard"
        case .good: "Good"
        case .easy: "Easy"
        }
    }

    /// Days of mastery gained or lost.
    var masteryChange: Int { rawValue }
}

/// One sitting: which cards are left, which are done, and which is on the stage.
@Observable
final class StudySession: Identifiable {
    enum Outcome { case requeued, reviewed }

    /// The deck being studied. `nil` for a review, which draws on every deck.
    let deckID: Deck.ID?
    private var allCards: [Card.ID]
    private(set) var queue: [Card.ID]
    private(set) var reviewed: [Card.ID] = []
    private(set) var activeID: Card.ID?
    /// Changes whenever a rating or a deletion brings up a new card.
    private(set) var turn = 0
    var isFlipped = false

    private var hardCounts: [Card.ID: Int] = [:]

    /// Starts at `first` when given, keeping the rest in order behind it.
    init(cards: [Card.ID], startingAt first: Card.ID? = nil, deckID: Deck.ID? = nil) {
        self.deckID = deckID
        allCards = cards
        if let first, let index = cards.firstIndex(of: first) {
            queue = Array(cards[index...] + cards[..<index])
        } else {
            queue = cards
        }
        activeID = queue.first
    }

    var isComplete: Bool { activeID == nil }

    /// True for a deck that has no cards yet.
    var isEmpty: Bool { allCards.isEmpty }

    func select(_ id: Card.ID) {
        activeID = id
        isFlipped = false
    }

    /// Puts a card at the end of the queue and brings it up.
    func add(_ id: Card.ID) {
        allCards.append(id)
        queue.append(id)
        select(id)
    }

    /// Takes a card out of the lists. If it's the one on the stage, it stays there until another comes up.
    func remove(_ id: Card.ID) {
        allCards.removeAll { $0 == id }
        queue.removeAll { $0 == id }
        reviewed.removeAll { $0 == id }
        hardCounts[id] = nil
    }

    /// Puts the queue in the learner's own order after they've moved a card. It has the same place after a
    /// restart. The card on the stage stays there.
    func arrange(_ order: [Card.ID], moving id: Card.ID) {
        guard order.count == queue.count, Set(order) == Set(queue) else { return }
        queue = order
        allCards = allCards.moving(id, asIn: order)
    }

    /// Takes a card out for good. If it's the one on the stage, the card after it in the queue comes up.
    func delete(_ id: Card.ID) {
        let place = queue.firstIndex(of: id) ?? 0
        remove(id)
        guard id == activeID else { return }
        activeID = queue.isEmpty ? nil : queue[place % queue.count]
        isFlipped = false
        turn += 1
    }

    /// Again sends the card to the back of the queue. Hard does too, unless it is the
    /// second Hard in a row. Everything else finishes the card.
    @discardableResult
    func rate(_ rating: Rating) -> Outcome? {
        guard let id = activeID else { return nil }

        var outcome = Outcome.reviewed
        switch rating {
        case .again:
            outcome = .requeued
            hardCounts[id] = 0
        case .hard:
            let count = hardCounts[id, default: 0] + 1
            outcome = count >= 2 ? .reviewed : .requeued
            hardCounts[id] = count >= 2 ? 0 : count
        case .good, .easy:
            hardCounts[id] = 0
        }

        queue.removeAll { $0 == id }
        switch outcome {
        case .requeued:
            reviewed.removeAll { $0 == id }
            queue.append(id)
        case .reviewed:
            if !reviewed.contains(id) { reviewed.append(id) }
        }

        activeID = queue.first
        isFlipped = false
        turn += 1
        return outcome
    }

    func restart() {
        queue = allCards
        reviewed = []
        hardCounts = [:]
        activeID = queue.first
        isFlipped = false
        turn += 1
    }
}

nonisolated extension Array where Element: Hashable {
    /// Puts one element beside the neighbour it has in `order`, which can be missing some of the others or have
    /// them in another order. They stay as they are.
    func moving(_ element: Element, asIn order: [Element]) -> [Element] {
        guard let index = firstIndex(of: element), let place = order.firstIndex(of: element) else { return self }
        var moved = self
        moved.remove(at: index)
        if place > 0, let above = moved.firstIndex(of: order[place - 1]) {
            moved.insert(element, at: above + 1)
        } else if place + 1 < order.count, let below = moved.firstIndex(of: order[place + 1]) {
            moved.insert(element, at: below)
        } else {
            return self
        }
        return moved
    }
}
