import Foundation
import Observation
import OSLog

/// Owns every deck, folder and study record, and saves them to disk after each change.
@Observable
final class LibraryStore {
    private(set) var library: Library

    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar = Calendar.current
    @ObservationIgnored private let logger = Logger(subsystem: "me.abdul.tajnim.JunethFlashcard", category: "Library")

    /// Pass `fileURL: nil` to keep the library in memory, as tests and previews do.
    init(fileURL: URL?, now: @escaping () -> Date = { .now }) {
        self.fileURL = fileURL
        self.now = now
        let today = calendar.startOfDay(for: now())
        library = Self.load(from: fileURL) ?? SampleLibrary.make(
            today: today,
            tomorrow: calendar.date(byAdding: .day, value: 1, to: today) ?? today
        )
        // A new card is deleted if it's left blank, unless the app didn't get to quit properly.
        for deck in library.decks.indices { library.decks[deck].cards.removeAll(where: \.isBlank) }
    }

    static var defaultFileURL: URL {
        URL.applicationSupportDirectory.appending(path: "Juneth Flashcard/library.json")
    }

    // MARK: Lookup

    var decks: [Deck] { library.decks }
    var folders: [Folder] { library.folders }
    var looseDecks: [Deck] { decks.filter { $0.folderID == nil } }

    func decks(in folder: Folder) -> [Deck] { decks.filter { $0.folderID == folder.id } }

    func card(_ id: Card.ID) -> Card? { deck(containing: id)?.cards.first { $0.id == id } }

    func deck(_ id: Deck.ID) -> Deck? { decks.first { $0.id == id } }

    func deck(containing id: Card.ID) -> Deck? { decks.first { $0.cards.contains { $0.id == id } } }

    private func deckIndex(titled title: String) -> Int? {
        library.decks.firstIndex { $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame }
    }

    // MARK: Today's review

    private var today: Date { calendar.startOfDay(for: now()) }

    var dueCards: [Card] { decks.flatMap(\.cards).filter { $0.dueOn <= today } }

    private var reviewedToday: [Card] {
        decks.flatMap(\.cards).filter { card in card.reviewedOn.map { calendar.isDate($0, inSameDayAs: today) } ?? false }
    }

    var isReviewFinished: Bool { library.log.finishedDay == key(for: today) || dueCards.isEmpty }

    /// Everything in today's review, done or not.
    var todaysCards: [Card] {
        let ids = Set((dueCards + reviewedToday).map(\.id))
        return decks.flatMap(\.cards).filter { ids.contains($0.id) }
    }

    func finishReview() {
        library.log.finishedDay = key(for: today)
        save()
    }

    /// Reopens today's review. If every card was already done, today's cards become due again.
    func restoreReview() {
        library.log.finishedDay = nil
        if dueCards.isEmpty {
            let ids = Set(reviewedToday.map(\.id))
            updateCards { card in
                guard ids.isEmpty || ids.contains(card.id) else { return }
                card.dueOn = today
                card.reviewedOn = nil
            }
        }
        save()
    }

    /// Records a rating. A card that is done for today comes back tomorrow.
    func recordReview(of id: Card.ID, masteryChange: Int, isDoneForToday: Bool) {
        updateCards { card in
            guard card.id == id else { return }
            card.mastery = card.mastery.advanced(by: masteryChange)
            if isDoneForToday {
                card.reviewedOn = now()
                card.dueOn = calendar.date(byAdding: .day, value: 1, to: today) ?? today
            }
        }
        library.log.studiedDays.insert(key(for: today))
        save()
    }

    func addStudyTime(_ seconds: TimeInterval) {
        guard seconds > 0 else { return }
        library.log.secondsByDay[key(for: today), default: 0] += seconds
        save()
    }

    var studySecondsToday: TimeInterval { library.log.secondsByDay[key(for: today)] ?? 0 }

    /// Consecutive days studied, ending today, or yesterday if today has not started yet.
    var streak: Int {
        var day = today
        if !library.log.studiedDays.contains(key(for: day)) { day = previousDay(day) }
        var count = 0
        while library.log.studiedDays.contains(key(for: day)) {
            count += 1
            day = previousDay(day)
        }
        return count
    }

    private func previousDay(_ day: Date) -> Date { calendar.date(byAdding: .day, value: -1, to: day) ?? .distantPast }

    private func key(for day: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    // MARK: Editing

    /// Saves the text of an edited copy of a card. Everything else about the card stays as it is.
    func saveText(of draft: Card) {
        updateCards { card in
            if card.id == draft.id { card.takeText(from: draft) }
        }
        save()
    }

    func setStyle(_ style: CardStyle, forDeck id: Deck.ID) {
        guard let index = library.decks.firstIndex(where: { $0.id == id }) else { return }
        library.decks[index].style = style
        save()
    }

    /// Pass `nil` to go back to the painting the deck started with.
    func setPainting(_ painting: Painting?, forDeck id: Deck.ID) {
        guard let index = library.decks.firstIndex(where: { $0.id == id }) else { return }
        library.decks[index].painting = painting ?? .standard(forDeckAt: index)
        save()
    }

    func createDeck(titled title: String, drafts: [CardDraft]) {
        library.decks.append(Deck(title: title, painting: .standard(forDeckAt: decks.count), cards: cards(from: drafts)))
        save()
    }

    /// Adds to the deck with this title, creating it if there isn't one.
    func addCards(_ drafts: [CardDraft], toDeckTitled title: String) {
        guard let index = deckIndex(titled: title) else { return createDeck(titled: title, drafts: drafts) }
        library.decks[index].cards += cards(from: drafts)
        save()
    }

    /// Adds a card with nothing on it yet, to be written on the study screen. `nil` if the deck is gone.
    func addBlankCard(toDeck id: Deck.ID) -> Card.ID? {
        guard let index = library.decks.firstIndex(where: { $0.id == id }) else { return nil }
        let card = Card(question: "", answer: "", dueOn: today)
        library.decks[index].cards.append(card)
        save()
        return card.id
    }

    func deleteCard(_ id: Card.ID) {
        for deck in library.decks.indices { library.decks[deck].cards.removeAll { $0.id == id } }
        save()
    }

    private func cards(from drafts: [CardDraft]) -> [Card] {
        drafts.map { Card(question: $0.question, answer: $0.answer, dueOn: today) }
    }

    private func updateCards(_ change: (inout Card) -> Void) {
        for deck in library.decks.indices {
            for card in library.decks[deck].cards.indices { change(&library.decks[deck].cards[card]) }
        }
    }

    // MARK: Disk

    private static func load(from url: URL?) -> Library? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try JSONDecoder().decode(Library.self, from: data)
        } catch {
            // Keep a file we can't read instead of overwriting it with the sample decks.
            let backup = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: backup)
            return nil
        }
    }

    private func save() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(library).write(to: fileURL, options: .atomic)
        } catch {
            logger.error("Could not save the library: \(error.localizedDescription)")
        }
    }
}
