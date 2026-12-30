import Foundation
import Observation

/// One sitting: which cards are left, which are done, and which is on the stage.
@Observable
final class StudySession: Identifiable {
    enum Outcome {
        /// Comes back later in this session. The card is thrown off to the left.
        case requeued
        /// Done with for this session. The card is thrown off to the right.
        case reviewed
    }

    /// The deck being studied. `nil` for a review, which draws on every deck.
    let deckID: Deck.ID?
    /// Every card in the session, done or not.
    private(set) var allCards: [Card.ID]
    private(set) var queue: [Card.ID]
    private(set) var reviewed: [Card.ID] = []
    private(set) var activeID: Card.ID?
    /// Changes whenever a rating or a deletion brings up a new card.
    private(set) var turn = 0
    var isFlipped = false {
        didSet { noteAnswer() }
    }

    /// The cards whose answer has been up for long enough to be read.
    @ObservationIgnored private var answersSeen: Set<Card.ID> = []
    /// The answer that's up, and since when.
    @ObservationIgnored private var answerUp: (id: Card.ID, since: Date)?
    /// How long an answer has to be up to count as seen.
    static let timeToSee: TimeInterval = 2
    @ObservationIgnored private let now: () -> Date

    private var hardCounts: [Card.ID: Int] = [:]
    /// How each card stood before its ratings, oldest first.
    private var past: [Card.ID: [Standing]] = [:]

    private struct Standing {
        let hardCount: Int
        /// True if the learner went back to a card they were done with.
        let isReviewed: Bool
    }

    /// Starts at `first` when given, keeping the rest in order behind it.
    init(cards: [Card.ID], startingAt first: Card.ID? = nil, deckID: Deck.ID? = nil, now: @escaping () -> Date = { .now }) {
        self.now = now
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

    /// Whether the learner has seen a card's answer in this session. It goes on counting after the card is turned back.
    func hasSeenAnswer(of id: Card.ID) -> Bool {
        answersSeen.contains(id) || (answerUp.map { $0.id == id && isLongEnough($0.since) } ?? false)
    }

    private func isLongEnough(_ since: Date) -> Bool { now().timeIntervalSince(since) > Self.timeToSee }

    /// The card is remembered, as another can come up just before it's turned back.
    private func noteAnswer() {
        if let answerUp, isLongEnough(answerUp.since) { answersSeen.insert(answerUp.id) }
        guard isFlipped, let activeID else { return answerUp = nil }
        if answerUp?.id != activeID { answerUp = (activeID, now()) }
    }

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

    /// Puts cards that were made elsewhere at the end of the queue. The one on the stage stays there, and if there's
    /// none, the first of them comes up. Any it already has are left out.
    func join(_ ids: [Card.ID]) {
        let ids = ids.filter { !allCards.contains($0) }
        allCards += ids
        queue += ids
        guard activeID == nil, let first = ids.first else { return }
        activeID = first
        isFlipped = false
        turn += 1
    }

    /// Takes a card out of the lists. If it's the one on the stage, it stays there until another comes up.
    func remove(_ id: Card.ID) {
        allCards.removeAll { $0 == id }
        queue.removeAll { $0 == id }
        reviewed.removeAll { $0 == id }
        hardCounts[id] = nil
        past[id] = nil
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
        past[id, default: []].append(Standing(hardCount: hardCounts[id, default: 0], isReviewed: reviewed.contains(id)))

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

    /// Whether a card has been rated in this session.
    func canUndo(_ id: Card.ID) -> Bool { past[id]?.isEmpty == false }

    /// Takes back a card's last rating and brings it up with its answer showing, to be rated again. It goes to the
    /// front of the queue, unless it had been reviewed before that rating too.
    func undo(_ id: Card.ID) {
        guard let standing = past[id]?.popLast() else { return }
        hardCounts[id] = standing.hardCount
        queue.removeAll { $0 == id }
        if standing.isReviewed {
            if !reviewed.contains(id) { reviewed.append(id) }
        } else {
            reviewed.removeAll { $0 == id }
            queue.insert(id, at: 0)
        }
        activeID = id
        isFlipped = true
        turn += 1
    }

    func restart() {
        queue = allCards
        reviewed = []
        hardCounts = [:]
        past = [:]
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
