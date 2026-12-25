import Foundation
import Observation
import Testing
@testable import JunethFlashcard

@MainActor
struct LibraryStoreTests {
    /// A clock the test can move forward.
    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_790_000_000)
        /// A time on a day in September 2026.
        func set(day: Int, hour: Int, minute: Int = 0) {
            now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))!
        }
        func nextDay() { now = Calendar.current.date(byAdding: .day, value: 1, to: now)! }
    }

    private let clock = Clock()

    private func makeStore(fileURL: URL? = nil) -> LibraryStore {
        let clock = clock
        return LibraryStore(fileURL: fileURL, now: { clock.now })
    }

    private func titles(in store: LibraryStore, folder: Folder.ID? = nil) -> [String] {
        store.items(in: folder).map(\.title)
    }

    @Test func startsWithTheSampleDecks() {
        let store = makeStore()
        #expect(titles(in: store) == ["Data Structures", "Algorithms", "Networking", "Databases", "Computer Science 1st Semester"])
        #expect(store.folders.count == 1)
        #expect(store.dueCards.count == 4)
        #expect(!store.isReviewFinished)
    }

    @Test func reviewedCardsComeBackWhenFSRSSays() throws {
        let store = makeStore()
        let id = store.decks[1].cards[0].id
        func isDue() -> Bool { store.dueCards.contains { $0.id == id } }

        // A new card rated Good is remembered for 4.8 days.
        store.recordReview(of: id, rating: .good, comesBack: false)
        #expect(store.card(id)?.mastery.level == 2)
        #expect(store.dueCards.count == 3)
        #expect(store.todaysCards.count == 4)
        for _ in 1...4 {
            clock.nextDay()
            #expect(!isDue())
        }
        clock.nextDay()
        #expect(isDue())

        // Remembered again, it's put off for longer.
        store.recordReview(of: id, rating: .good, comesBack: false)
        let card = try #require(store.card(id))
        #expect(card.dueOn == Calendar.current.date(byAdding: .day, value: 27, to: Calendar.current.startOfDay(for: clock.now)))
        #expect(card.reviews.map(\.rating) == [.good, .good])
    }

    @Test func aCardThatComesBackIsDueUntilItsDone() throws {
        let store = makeStore()
        let id = store.decks[1].cards[0].id
        store.recordReview(of: id, rating: .good, comesBack: false)
        #expect(!store.dueCards.contains { $0.id == id })

        // Forgotten while its deck is studied, and left there.
        store.recordReview(of: id, rating: .again, comesBack: true)
        #expect(store.dueCards.contains { $0.id == id })

        // It's hardly remembered for an hour after this, but it's done for today.
        clock.now += 300
        store.recordReview(of: id, rating: .good, comesBack: false)
        #expect(!store.dueCards.contains { $0.id == id })
        #expect(store.card(id)?.mastery.level == 1)
        clock.nextDay()
        #expect(store.dueCards.contains { $0.id == id })
    }

    @Test func waitsAreCappedAndANewCardsFirstOneMore() throws {
        let store = makeStore()
        let calendar = Calendar.current
        func wait(for id: Card.ID) throws -> Int {
            let due = try #require(store.card(id)?.dueOn)
            return try #require(calendar.dateComponents([.day], from: calendar.startOfDay(for: clock.now), to: due).day)
        }
        let new = store.decks[1].cards[0].id
        store.recordReview(of: new, rating: .easy, comesBack: false)
        #expect(try wait(for: new) == 14)
        // FSRS would now leave it for months.
        for _ in 1...14 { clock.nextDay() }
        store.recordReview(of: new, rating: .easy, comesBack: false)
        #expect(try wait(for: new) == 60)

        // Known since before FSRS, so it isn't new.
        let known = store.decks[3].cards[0].id
        store.recordReview(of: known, rating: .easy, comesBack: false)
        #expect(try wait(for: known) == 60)

        // Forgotten first, so it's back tomorrow.
        let forgotten = try #require(store.addBlankCard(toDeck: store.decks[0].id))
        store.recordReview(of: forgotten, rating: .again, comesBack: true)
        store.recordReview(of: forgotten, rating: .again, comesBack: true)
        store.recordReview(of: forgotten, rating: .easy, comesBack: false)
        #expect(try wait(for: forgotten) == 1)
    }

    @Test func anUndoneRatingNeverHappened() throws {
        let store = makeStore()
        let card = store.dueCards[0]
        store.recordReview(of: card.id, rating: .again, comesBack: true)
        let once = store.card(card.id)
        #expect(store.daysUntilDue(card.id) == 0)
        store.recordReview(of: card.id, rating: .easy, comesBack: false)
        #expect(try #require(store.daysUntilDue(card.id)) >= 1)
        // What was written since the rating is kept.
        store.write([Block(.title, "Rewritten")], on: .front, of: card.id)

        store.undoReview(of: card.id)
        #expect(store.card(card.id)?.schedule == once?.schedule)
        #expect(store.card(card.id)?.front.map(\.text.string) == ["Rewritten"])
        store.undoReview(of: card.id)
        #expect(store.card(card.id)?.schedule == card.schedule)
        let library = store.library
        store.undoReview(of: card.id)
        #expect(store.library == library)
    }

    @Test func aDayWithNothingDueHasNoReviewToRestore() throws {
        let store = makeStore()
        for card in store.decks.flatMap(\.cards) { store.recordReview(of: card.id, rating: .easy, comesBack: false) }
        #expect(store.canRestoreReview)
        clock.nextDay()
        #expect(store.isReviewFinished && !store.canRestoreReview)
        let library = store.library
        store.restoreReview()
        #expect(store.library == library)
    }

    @Test func schedulesSurviveARelaunch() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/library.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = makeStore(fileURL: url)
        let id = store.dueCards[0].id
        store.recordReview(of: id, rating: .hard, comesBack: true)
        store.recordReview(of: id, rating: .hard, comesBack: false)
        let saved = try #require(makeStore(fileURL: url).card(id))
        #expect(saved == store.card(id))
        #expect(saved.memory != nil && saved.reviews.count == 2)
    }

    @Test func reviewEndsWhenNothingIsDueAndCanBeRestored() {
        let store = makeStore()
        for card in store.dueCards { store.recordReview(of: card.id, rating: .good, comesBack: false) }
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
        store.recordReview(of: card, rating: .again, comesBack: true)
        clock.nextDay()
        #expect(store.streak == 1)
        store.recordReview(of: card, rating: .again, comesBack: true)
        #expect(store.streak == 2)
        clock.nextDay()
        clock.nextDay()
        #expect(store.streak == 0)
    }

    @Test func aNewDayStartsAtFourInTheMorning() throws {
        clock.set(day: 21, hour: 23)
        let store = makeStore()
        let id = store.dueCards[0].id
        store.recordReview(of: id, rating: .again, comesBack: true)
        #expect(store.streak == 1)

        // Still the 21st's review after midnight, so what's done now is due on the 22nd.
        clock.set(day: 22, hour: 3, minute: 59)
        #expect(store.dueCards.count == 4)
        store.recordReview(of: id, rating: .again, comesBack: false)
        #expect(store.card(id)?.dueOn == Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 22)))
        #expect(store.daysUntilDue(id) == 1)
        #expect(store.dueCards.count == 3 && store.todaysCards.count == 4)
        #expect(store.streak == 1)
        store.finishReview()

        clock.set(day: 22, hour: 4)
        #expect(!store.isReviewFinished)
        #expect(store.dueCards.contains { $0.id == id })
        store.recordReview(of: id, rating: .good, comesBack: false)
        #expect(store.streak == 2)
    }

    /// The hour is skipped or repeated before 4 am when the clocks change.
    @Test(arguments: [(3, 29), (10, 25)]) func theDayStartsAtFourWhenTheClocksChange(month: Int, day: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)))
        }
        #expect(try calendar.studyDay(for: date(day, 3, 59)) == date(day - 1))
        #expect(try calendar.studyDay(for: date(day, 4)) == date(day))
        #expect(try calendar.studyDay(for: date(day, 23, 59)) == date(day))
    }

    @Test func screensAreToldOfANewDay() {
        nonisolated final class Flag: @unchecked Sendable { var isSet = false }
        clock.set(day: 21, hour: 23)
        let store = makeStore()
        let changed = Flag()
        withObservationTracking { _ = store.dueCards } onChange: { changed.isSet = true }
        clock.set(day: 22, hour: 3, minute: 59)
        store.noticeNewDay()
        #expect(!changed.isSet)
        clock.set(day: 22, hour: 4)
        store.noticeNewDay()
        #expect(changed.isSet)
    }

    @Test func newDecksAndFoldersAreNumberedUntilNamed() {
        let store = makeStore()
        let first = store.createDeck()
        #expect(store.createDeck().title == "untitled deck 2")
        #expect(store.createFolder().title == "untitled folder")
        #expect(store.createFolder().title == "untitled folder 2")
        #expect(first.title == "untitled deck")

        store.rename(first.id, to: "  Compilers ")
        #expect(store.deck(first.id)?.title == "Compilers")
        #expect(store.createDeck().title == "untitled deck")
    }

    @Test func aBlankNameLeavesTheOldOne() {
        let store = makeStore()
        let folder = store.createFolder()
        store.rename(folder.id, to: " \n")
        #expect(store.folders.last == folder)
        store.rename(folder.id, to: "Languages")
        #expect(store.folders.last?.title == "Languages")
    }

    @Test func aDeckMadeInAFolderStaysInIt() {
        let store = makeStore()
        let folder = store.createFolder()
        let home = store.items(in: nil)
        let deck = store.createDeck(in: folder.id)
        #expect(store.decks(in: folder) == [deck])
        #expect(store.items(in: nil) == home)
    }

    @Test func onlyEmptyDecksAndFoldersAreDiscarded() {
        let store = makeStore()
        let before = store.library
        for id in store.decks.map(\.id) + store.folders.map(\.id) { store.discardIfEmpty(id) }
        #expect(store.library == before)
        store.discardIfEmpty(store.createDeck().id)
        store.discardIfEmpty(store.createFolder().id)
        #expect(store.library == before)
    }

    @Test func survivesARelaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "library.json")
        let store = makeStore(fileURL: url)
        store.setStyle(CardStyle(card: RGB(0xFFE4B5), typeface: .mono), forDeck: store.decks[0].id)
        store.rename(store.createDeck(in: store.createFolder().id).id, to: "Compilers")
        #expect(makeStore(fileURL: url).library == store.library)
    }

    @Test func blankCardLeftByACrashIsGoneNextTime() {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "library.json")
        let store = makeStore(fileURL: url)
        let deck = store.decks[0]
        #expect(store.addBlankCard(toDeck: deck.id) != nil)
        #expect(makeStore(fileURL: url).deck(deck.id)?.cards == deck.cards)
    }

    @Test func writingOnASideKeepsTheRestOfTheCard() throws {
        let store = makeStore()
        let card = store.decks[0].cards[0]
        let others = store.decks[1].cards
        store.recordReview(of: card.id, rating: .good, comesBack: false)
        store.write([Block(.body, " \n"), Block(.title, "What is a hash table?"), Block(.body), Block(.code, "    return 1"), Block(.body)], on: .front, of: card.id)

        let saved = try #require(store.card(card.id))
        #expect(saved.front.map(\.text.string) == ["What is a hash table?", "", "    return 1"])
        #expect(saved.back == card.back)
        #expect(saved.name == card.name)
        #expect(saved.reviews.map(\.rating) == [.good])
        #expect(store.decks[1].cards == others)
    }

    @Test func aCardMovedInTheQueueKeepsItsPlaceInTheDeck() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/library.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = makeStore(fileURL: url)
        let deck = store.decks[0].id
        for name in ["B", "C", "D"] {
            let id = try #require(store.addBlankCard(toDeck: deck))
            store.write([Block(.title, name)], on: .front, of: id)
        }
        let ids = try #require(store.deck(deck)).cards.map(\.id)
        // The first was reviewed, and the second sent to the back.
        store.moveCard(ids[3], asIn: [ids[3], ids[2], ids[1]])
        #expect(store.deck(deck)?.cards.map(\.id) == [ids[0], ids[1], ids[3], ids[2]])
        store.moveCard(ids[0], asIn: [ids[3], ids[0], ids[2]])
        #expect(store.deck(deck)?.cards.map(\.id) == [ids[1], ids[3], ids[0], ids[2]])
        #expect(makeStore(fileURL: url).deck(deck)?.cards.map(\.id) == [ids[1], ids[3], ids[0], ids[2]])
    }

    @Test func aSeparatorAtTheEndIsKept() throws {
        let store = makeStore()
        let card = store.decks[0].cards[0]
        store.write([Block(.body, "One"), .separator(.light), Block(.body)], on: .back, of: card.id)
        let back = try #require(store.card(card.id)?.back)
        #expect(back.map(\.kind) == [.title, .separator])
        #expect(try JSONDecoder().decode([Block].self, from: JSONEncoder().encode(back)) == back)
    }

    @Test func aSideLeftBlankStartsOver() throws {
        let store = makeStore()
        let card = store.decks[0].cards[0]
        store.write([Block(.code), Block(.body, " ")], on: .back, of: card.id)
        let back = try #require(store.card(card.id)?.back)
        #expect(back.map(\.kind) == [.title] && back.isBlank)
    }

    @Test func aCardGoesByItsNameOrTheFirstLineOfItsFront() {
        var card = Card(dueOn: .now)
        #expect(card.title == "New card")
        card[.front] = [Block(.body), Block(.title, "  A question "), Block(.body, "More")]
        #expect(card.title == "A question")
        card.name = "Name"
        #expect(card.title == "Name")
    }

    /// Cards used to have a fixed set of texts instead of pages.
    @Test func convertsOldCardsAndKeepsACopyOfTheirFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "library.json"), copy = folder.appending(path: "library.before-pages.json")
        let id = UUID()
        let old = Data("""
        {"decks": [{"id": "\(UUID())", "title": "T", "painting": "AlpineDawn", "style": {}, "cards": [
            {"id": "\(id)", "name": "N", "question": "Q", "code": "  c\\nd", "hint": "H", "answer": "A", "detail": "D", "note": "O",
             "mastery": 4, "dueOn": 12, "reviewedOn": 6},
            {"id": "\(UUID())", "question": "Q2", "answer": "\(String(repeating: "a", count: 81))", "mastery": 0, "dueOn": 0}
        ]}], "folders": [], "log": {"studiedDays": [], "secondsByDay": {}}}
        """.utf8)
        try old.write(to: url)

        let store = makeStore(fileURL: url)
        let card = try #require(store.card(id))
        #expect(card.name == "N" && card.mastery.level == 4)
        #expect(card.dueOn == Date(timeIntervalSinceReferenceDate: 12) && card.reviewedOn == Date(timeIntervalSinceReferenceDate: 6))
        #expect(card.front.map(\.kind) == [.title, .code, .body])
        #expect(card.front.map(\.text.string) == ["Q", "  c\nd", "H"])
        #expect(card.back.map(\.kind) == [.title, .body, .body])
        #expect(card.back.map(\.text.string) == ["A", "D", "O"])
        #expect(card.back.map(\.decoration) == [nil, nil, .block])
        #expect(store.decks[0].cards[1].back.map(\.kind) == [.title])

        #expect(try Data(contentsOf: copy) == old)
        store.finishReview()
        #expect(makeStore(fileURL: url).library == store.library)
        #expect(try Data(contentsOf: copy) == old)
    }

    @Test func stylingADeckLeavesTheOthersAlone() {
        let store = makeStore()
        store.setStyle(CardStyle(typeface: .mono), forDeck: store.decks[0].id)
        #expect(store.decks[0].style.typeface == .mono)
        #expect(store.decks.dropFirst().allSatisfy { $0.style == CardStyle() })
    }

    @Test func cardsAddedToADeckShareItsStyle() throws {
        let store = makeStore()
        let style = CardStyle(card: RGB(0xFFE4B5), typeface: .mono)
        store.setStyle(style, forDeck: store.decks[0].id)
        let added = try #require(store.addBlankCard(toDeck: store.decks[0].id))
        #expect(store.deck(containing: added)?.style == style)
    }

    /// Libraries saved before decks had styles kept one on each card.
    @Test func movesASavedCardStyleToItsDeck() throws {
        func deck(cardStyles: String...) throws -> Deck {
            let cards = cardStyles.map {
                #"{"id": "\#(UUID())", "question": "Q", "answer": "A", "mastery": 0, "dueOn": 0, "style": \#($0)}"#
            }
            let json = #"{"id": "\#(UUID())", "title": "T", "painting": "AlpineDawn", "cards": [\#(cards.joined(separator: ","))]}"#
            return try JSONDecoder().decode(Deck.self, from: Data(json.utf8))
        }
        let styled = try deck(cardStyles: "{}", ##"{"card": "#B17D55", "typeface": "mono"}"##, ##"{"card": "#000000"}"##)
        #expect(styled.style == CardStyle(card: RGB(0xB17D55), typeface: .mono))
        #expect(styled.cards.count == 3)
        #expect(try deck(cardStyles: "{}").style == CardStyle())

        // Once the deck has a style, even the default one, that's what counts.
        var reset = styled
        reset.style = CardStyle()
        #expect(try JSONDecoder().decode(Deck.self, from: JSONEncoder().encode(reset)) == reset)
    }

    /// Cards saved before fonts were saved have no typeface.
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

    @Test func blankCardIsAddedToItsDeckAndCanBeWrittenOrDeleted() throws {
        let store = makeStore()
        let deck = store.decks[1]
        let id = try #require(store.addBlankCard(toDeck: deck.id))
        #expect(store.deck(deck.id)?.cards.last?.id == id)
        #expect(store.dueCards.contains { $0.id == id })
        let blank = try #require(store.card(id))
        #expect(blank.isBlank)
        #expect(blank.front.map(\.kind) == [.title] && blank.back.map(\.kind) == [.title])

        store.write([Block(.subtitle, "Only an answer")], on: .back, of: id)
        #expect(store.card(id)?.isBlank == false)

        store.deleteCard(id)
        #expect(store.deck(deck.id)?.cards == deck.cards)
        #expect(store.addBlankCard(toDeck: UUID()) == nil)
    }

    @Test func decksAndFoldersKeepTheOrderTheyArePutIn() {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "library.json")
        let store = makeStore(fileURL: url)
        let ids = store.items(in: nil).map(\.id)
        store.arrange([ids[4], ids[2], ids[0], ids[1], ids[3]])
        let expected = ["Computer Science 1st Semester", "Networking", "Data Structures", "Algorithms", "Databases"]
        #expect(titles(in: store) == expected)
        #expect(titles(in: makeStore(fileURL: url)) == expected)
    }

    @Test func newDecksGoAfterTheOthersAndBeforeFoldersBelowThem() {
        let store = makeStore()
        let deck = store.createDeck()
        let folder = store.createFolder()
        #expect(store.items(in: nil).map(\.id).suffix(3) == [deck.id, store.folders[0].id, folder.id])
    }

    @Test func aDeckMovesIntoAFolderAndBackOut() {
        let store = makeStore()
        let semester = store.folders[0]
        let deck = store.decks[0]
        store.moveDeck(deck.id, to: semester.id)
        #expect(titles(in: store, folder: semester.id) == ["Logic", "Data Structures"])
        #expect(!titles(in: store).contains("Data Structures"))
        #expect(store.deck(deck.id)?.cards == deck.cards)
        store.moveDeck(deck.id, to: nil)
        #expect(titles(in: store).last == "Data Structures")
        #expect(titles(in: store, folder: semester.id) == ["Logic"])
    }

    @Test func deletingAFolderDeletesItsDecksOnly() {
        let store = makeStore()
        store.delete(store.folders[0].id)
        #expect(titles(in: store) == ["Data Structures", "Algorithms", "Networking", "Databases"])
        #expect(store.decks.count == 4)
        store.delete(store.decks[1].id)
        #expect(titles(in: store) == ["Data Structures", "Networking", "Databases"])
        #expect(Set(store.library.order) == Set(store.decks.map(\.id)))
    }

    private func addCard(to deck: Deck, in store: LibraryStore) throws -> Deck {
        let id = try #require(store.addBlankCard(toDeck: deck.id))
        store.write([Block(.title, "Another")], on: .front, of: id)
        store.write([Block(.title, "Answer")], on: .back, of: id)
        return try #require(store.deck(deck.id))
    }

    @Test func whatIsDeletedComesBackWhereItWas() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "library.json")
        let store = makeStore(fileURL: url)
        _ = try addCard(to: store.decks[1], in: store)
        let before = store.library
        let shown = [nil, store.folders[0].id].map { store.items(in: $0) }
        let deck = store.decks[1], semester = store.folders[0], card = deck.cards[0]
        for delete in [{ store.delete(deck.id) }, { store.delete(semester.id) }, { store.deleteCard(card.id) }] {
            delete()
            #expect(makeStore(fileURL: url).binnedItems == store.binnedItems)
            store.restore(try #require(store.binnedItems.first).id)
            #expect([nil, semester.id].map { store.items(in: $0) } == shown)
            #expect(Set(store.library.order) == Set(before.order) && store.library.order.count == before.order.count)
            #expect(store.binnedItems.isEmpty)
        }
    }

    @Test func theBinIsClearedAfter30Days() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "library.json")
        let store = makeStore(fileURL: url)
        store.delete(store.decks[0].id)
        let item = try #require(store.binnedItems.first)
        #expect(store.daysLeft(for: item) == 30)
        for _ in 1...29 { clock.nextDay() }
        #expect(store.daysLeft(for: item) == 1 && store.binnedItems == [item])
        #expect(makeStore(fileURL: url).binnedItems == [item])
        clock.nextDay()
        #expect(store.binnedItems.isEmpty)
        #expect(makeStore(fileURL: url).library.bin.isEmpty)
    }

    /// In either order, nothing is lost or doubled.
    @Test func aCardAndItsDeckComeBackSeparately() throws {
        for cardFirst in [true, false] {
            let store = makeStore()
            let deck = try addCard(to: store.decks[1], in: store)
            store.deleteCard(deck.cards[0].id)
            store.delete(deck.id)
            let (binnedDeck, binnedCard) = (store.binnedItems[0].id, store.binnedItems[1].id)
            store.restore(cardFirst ? binnedCard : binnedDeck)
            if cardFirst { #expect(store.deck(deck.id)?.cards == [deck.cards[0]]) }
            store.restore(cardFirst ? binnedDeck : binnedCard)
            #expect(Set(store.deck(deck.id)?.cards ?? []) == Set(deck.cards))
            #expect(store.deck(deck.id)?.cards.count == deck.cards.count)
            #expect(store.library.order.filter { $0 == deck.id }.count == 1)
        }
    }

    @Test func aDeckWhoseFolderIsGoneComesBackToTheHomeScreen() throws {
        let store = makeStore()
        let semester = store.folders[0]
        let deck = try #require(store.decks(in: semester).first)
        store.delete(deck.id)
        let item = store.binnedItems[0].id
        store.delete(semester.id)
        store.restore(item)
        #expect(store.items(in: nil).contains { $0.id == deck.id })
    }

    @Test func blankThingsAreNotKeptAndTheBinCanBeEmptied() throws {
        let store = makeStore()
        store.deleteCard(try #require(store.addBlankCard(toDeck: store.decks[0].id)))
        store.discardIfEmpty(store.createDeck().id)
        #expect(store.binnedItems.isEmpty)
        for deck in store.decks.prefix(3) { store.delete(deck.id) }
        store.discard(store.binnedItems[1].id)
        #expect(store.binnedItems.count == 2)
        store.emptyBin()
        #expect(store.library.bin.isEmpty)
    }

    /// Libraries saved before there was a bin have none.
    @Test func readsALibrarySavedWithoutABin() throws {
        let library = makeStore().library
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(library)) as? [String: Any])
        json["bin"] = nil
        #expect(try JSONDecoder().decode(Library.self, from: JSONSerialization.data(withJSONObject: json)) == library)
    }

    /// Libraries saved before tiles could be moved have no order.
    @Test func readsALibrarySavedWithoutAnOrder() throws {
        let library = makeStore().library
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(library)) as? [String: Any])
        json["order"] = nil
        var read = try JSONDecoder().decode(Library.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(read.order.isEmpty)
        read.tidyOrder()
        #expect(read == library)
    }
}
