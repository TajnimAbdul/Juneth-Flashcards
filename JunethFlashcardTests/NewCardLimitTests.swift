import Foundation
import Testing
@testable import JunethFlashcard

/// Today's review brings up a limited number of cards that have never been rated.
@MainActor
final class NewCardLimitTests {
    private final class Clock {
        var now = Date.distantPast
        /// A time on a day in September 2026.
        func set(day: Int, hour: Int, minute: Int = 0) {
            now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))!
        }
    }

    private let clock = Clock()
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var url: URL { folder.appending(path: "library.json") }

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        clock.set(day: 21, hour: 12)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func openStore() -> LibraryStore {
        let clock = clock
        return LibraryStore(fileURL: url, now: { clock.now })
    }

    private func makeStore(_ decks: [Card]...) throws -> LibraryStore {
        let decks = decks.map { Deck(title: "Deck", painting: .bundled(.alpineDawn), cards: $0) }
        try JSONEncoder().encode(Library(decks: decks, folders: [])).write(to: url)
        return openStore()
    }

    /// Cards made on a day in September, a minute after one another.
    private func newCards(_ count: Int, day: Int = 20, hour: Int = 9) -> [Card] {
        clock.set(day: day, hour: hour)
        defer { clock.set(day: 21, hour: 12) }
        let start = clock.now, today = Calendar.current.studyDay(for: start)
        return (0..<count).map {
            var card = Card(name: "New \($0)", question: "Q", answer: "A", dueOn: today)
            card.createdOn = start + Double($0) * 60
            return card
        }
    }

    private func startedCards(_ count: Int) -> [Card] {
        (0..<count).map { Card(name: "Started \($0)", question: "Q", answer: "A", mastery: Mastery(level: 3), dueOn: .distantPast) }
    }

    private func start(_ cards: some Sequence<Card>, in store: LibraryStore) {
        for card in cards { store.recordReview(of: card.id, rating: .good, comesBack: false) }
    }

    @Test func twentyNewCardsComeUpAcrossAllDecks() throws {
        let store = try makeStore(newCards(15) + startedCards(25), newCards(15, hour: 11))
        #expect(store.newCardLimit == .cards(20))
        #expect(store.dueCards.count == 45)
        #expect(store.dueCards.count(where: \.isNew) == 20)
        #expect(store.heldBackCount == 10)
        #expect(!store.isReviewFinished)
    }

    @Test func theOldestNewCardsComeFirst() throws {
        let big = newCards(30, day: 20), small = newCards(5, day: 18), old = Card(name: "Undated", dueOn: small[0].dueOn)
        let store = try makeStore(big, small + [old])
        #expect(store.dueCards.map(\.id) == ([old] + small + big.prefix(14)).map(\.id))

        // One made just now is the youngest, though its deck comes first.
        let added = try #require(store.addBlankCard(toDeck: store.decks[0].id))
        #expect(store.card(added)?.createdOn == clock.now)
        #expect(!store.dueCards.contains { $0.id == added })
        store.newCardLimit = .unlimited
        #expect(store.dueCards.last?.id == added)
    }

    @Test func onlyCardsNeverRatedAreNew() throws {
        #expect(Card(dueOn: .now).isNew)
        // From before FSRS, so there's no log of their reviews.
        #expect(!Card(mastery: Mastery(level: 1), dueOn: .now).isNew)
        #expect(!Card(dueOn: .now, reviewedOn: .now).isNew)

        let known = Card(name: "Known", mastery: Mastery(level: 2), dueOn: .distantPast), new = newCards(1)[0]
        let store = try makeStore([known, new])
        for id in [known.id, new.id] { store.recordReview(of: id, rating: .again, comesBack: true) }
        #expect(store.card(known.id)?.isNew == false && store.card(new.id)?.isNew == false)
        // Only the new one was started now.
        #expect(store.card(known.id)?.startedOn == nil)
        #expect(store.card(new.id)?.startedOn == clock.now)
        let started = clock.now
        clock.now += 60
        store.recordReview(of: new.id, rating: .good, comesBack: false)
        #expect(store.card(new.id)?.startedOn == started)
    }

    @Test func startedCardsAreNeverLimited() throws {
        let store = try makeStore(newCards(8) + startedCards(3))
        store.newCardLimit = .cards(5)
        let first = store.dueCards.filter(\.isNew)
        for card in first { store.recordReview(of: card.id, rating: .again, comesBack: true) }
        // All five were forgotten and are still to be done, and no more new ones take their place.
        #expect(store.dueCards.count == 8 && store.dueCards.filter(\.isNew).isEmpty)
        #expect(Set(first.map(\.id)).isSubset(of: store.dueCards.map(\.id)))
        #expect(store.heldBackCount == 3)
    }

    @Test func newCardsStartedInADeckCount() throws {
        let cards = newCards(30)
        let store = try makeStore(cards)
        // The review would've left these for another day.
        start(cards.suffix(8), in: store)
        #expect(store.dueCards.map(\.id) == cards.prefix(12).map(\.id))
        #expect(store.heldBackCount == 10)

        // More than the limit, which leaves none for the review.
        start(cards.prefix(15), in: store)
        #expect(store.dueCards.isEmpty && store.isReviewFinished)
        #expect(store.heldBackCount == 7)
    }

    @Test func undoingTheFirstRatingGivesItsPlaceBack() throws {
        let cards = newCards(4)
        let store = try makeStore(cards)
        store.newCardLimit = .cards(2)
        store.recordReview(of: cards[3].id, rating: .again, comesBack: true)
        store.recordReview(of: cards[3].id, rating: .good, comesBack: false)
        #expect(store.dueCards.map(\.id) == [cards[0].id])
        store.undoReview(of: cards[3].id)
        #expect(store.dueCards.map(\.id) == [cards[3].id, cards[0].id])
        store.undoReview(of: cards[3].id)
        #expect(store.dueCards.map(\.id) == [cards[0].id, cards[1].id])
        #expect(store.card(cards[3].id) == cards[3])
    }

    @Test func theCountStartsAgainAtFour() throws {
        let cards = newCards(50)
        let store = try makeStore(cards)
        clock.set(day: 21, hour: 23)
        start(cards.prefix(10), in: store)
        // Still the 21st after midnight.
        clock.set(day: 22, hour: 1)
        start(cards[10..<20], in: store)
        clock.set(day: 22, hour: 3, minute: 59)
        #expect(store.dueCards.filter(\.isNew).isEmpty)
        #expect(store.heldBackCount == 30)
        // The dates outlast the app.
        #expect(openStore().heldBackCount == 30)

        clock.set(day: 22, hour: 4)
        #expect(store.dueCards.filter(\.isNew).map(\.id) == cards[20..<40].map(\.id))
        #expect(store.heldBackCount == 10)
    }

    @Test func deletingACardStartedTodayDoesntMakeRoom() throws {
        let cards = newCards(9), others = newCards(3, day: 19)
        let store = try makeStore(cards, others)
        store.newCardLimit = .cards(5)
        start([cards[0]] + others, in: store)
        #expect(store.heldBackCount == 7)
        store.deleteCard(cards[0].id)
        store.delete(store.decks[1].id)
        #expect(store.dueCards.map(\.id) == [cards[1].id])
        #expect(store.heldBackCount == 7)
    }

    @Test func theLimitCanBeChangedAndIsSaved() throws {
        let store = try makeStore(newCards(60) + startedCards(1))
        #expect(NewCardLimit.choices.map(\.name) == ["None", "5", "10", "15", "20", "30", "40", "50", "No limit"])
        for (limit, due) in zip(NewCardLimit.choices, [0, 5, 10, 15, 20, 30, 40, 50, 60]) {
            store.newCardLimit = limit
            #expect(store.dueCards.count == due + 1)
            #expect(store.heldBackCount == 60 - due)
            #expect(openStore().newCardLimit == limit)
            #expect(openStore().library == store.library)
        }
    }

    @Test func librariesSavedWithoutALimitGetTwenty() throws {
        _ = try makeStore(newCards(1))
        var saved = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(saved.removeValue(forKey: "newCardLimit") as? Int == 20)
        try JSONSerialization.data(withJSONObject: saved).write(to: url)
        let store = openStore()
        #expect(store.decks[0].title == "Deck")
        #expect(store.newCardLimit == .cards(20))
    }

    @Test func resumingAfterTheReviewLeavesOutHeldBackCards() throws {
        let cards = newCards(6), known = startedCards(2)
        let store = try makeStore(cards + known)
        store.newCardLimit = .cards(1)
        #expect(store.cardsToResume == store.dueCards)
        start(store.dueCards, in: store)
        #expect(store.isReviewFinished)
        #expect(store.cardsToResume.map(\.id) == [cards[0].id] + known.map(\.id))
        // Restoring it doesn't bring them in either.
        store.restoreReview()
        #expect(store.dueCards.map(\.id) == [cards[0].id] + known.map(\.id))
        #expect(store.heldBackCount == 5)
    }

    @Test func resumingWithNothingStartedShowsEveryCard() throws {
        let cards = newCards(6)
        let store = try makeStore(cards)
        store.newCardLimit = .cards(0)
        #expect(store.isReviewFinished && !store.canRestoreReview)
        #expect(store.cardsToResume.map(\.id) == cards.map(\.id))
    }
}
