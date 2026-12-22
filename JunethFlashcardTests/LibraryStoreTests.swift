import Foundation
import Testing
@testable import JunethFlashcard

@MainActor
struct LibraryStoreTests {
    /// A clock the test can move forward.
    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_790_000_000)
        func nextDay() { now = Calendar.current.date(byAdding: .day, value: 1, to: now)! }
    }

    private let clock = Clock()

    private func makeStore(fileURL: URL? = nil) -> LibraryStore {
        let clock = clock
        return LibraryStore(fileURL: fileURL, now: { clock.now })
    }

    @Test func startsWithTheSampleDecks() {
        let store = makeStore()
        #expect(store.looseDecks.map(\.title) == ["Data Structures", "Algorithms", "Networking", "Databases"])
        #expect(store.folders.count == 1)
        #expect(store.dueCards.count == 4)
        #expect(!store.isReviewFinished)
    }

    @Test func reviewedCardsComeBackTomorrow() {
        let store = makeStore()
        let card = store.dueCards[0]
        store.recordReview(of: card.id, masteryChange: 1, isDoneForToday: true)
        #expect(store.card(card.id)?.mastery.day == 3)
        #expect(store.dueCards.count == 3)
        #expect(store.todaysCards.count == 4)

        clock.nextDay()
        #expect(store.dueCards.contains { $0.id == card.id })
    }

    @Test func reviewEndsWhenNothingIsDueAndCanBeRestored() {
        let store = makeStore()
        for card in store.dueCards { store.recordReview(of: card.id, masteryChange: 1, isDoneForToday: true) }
        #expect(store.isReviewFinished)
        store.restoreReview()
        #expect(!store.isReviewFinished)
        #expect(store.dueCards.count == 4)
    }

    @Test func finishingEarlyLastsUntilTomorrow() {
        let store = makeStore()
        store.finishReview()
        #expect(store.isReviewFinished)
        clock.nextDay()
        #expect(!store.isReviewFinished)
    }

    @Test func streakCountsConsecutiveDays() {
        let store = makeStore()
        let card = store.dueCards[0].id
        #expect(store.streak == 0)
        store.recordReview(of: card, masteryChange: 0, isDoneForToday: false)
        clock.nextDay()
        #expect(store.streak == 1)
        store.recordReview(of: card, masteryChange: 0, isDoneForToday: false)
        #expect(store.streak == 2)
        clock.nextDay()
        clock.nextDay()
        #expect(store.streak == 0)
    }

    @Test func addingCardsMatchesTitlesWithoutCase() {
        let store = makeStore()
        store.addCards([CardDraft(question: "Q", answer: "A")], toDeckTitled: "algorithms")
        #expect(store.decks.count == 5)
        #expect(store.decks.first { $0.title == "Algorithms" }?.cards.count == 2)
        store.addCards([CardDraft(question: "Q", answer: "A")], toDeckTitled: "Compilers")
        #expect(store.decks.last?.title == "Compilers")
    }

    @Test func survivesARelaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "library.json")
        let store = makeStore(fileURL: url)
        let card = store.dueCards[0].id
        store.setStyle(CardStyle(card: RGB(0xFFE4B5), typeface: .mono), for: card)
        store.createDeck(titled: "Compilers", drafts: [CardDraft(question: "Q", answer: "A")])
        #expect(makeStore(fileURL: url).library == store.library)
    }

    @Test func stylingACardLeavesTheOthersAlone() {
        let store = makeStore()
        let cards = store.dueCards
        store.setStyle(CardStyle(typeface: .mono), for: cards[0].id)
        #expect(store.card(cards[0].id)?.style.typeface == .mono)
        #expect(store.card(cards[1].id)?.style == CardStyle())
    }

    /// Cards saved before fonts were kept per card have no typeface.
    @Test func readsStylesSavedWithoutATypeface() throws {
        let style = try JSONDecoder().decode(CardStyle.self, from: Data("{}".utf8))
        #expect(style.typeface == nil)
    }

    @Test func keepsAFileItCannotRead() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "library.json")
        try Data("not json".utf8).write(to: url)
        #expect(makeStore(fileURL: url).decks.count == 5)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(files.contains { $0.contains("unreadable") })
    }
}
