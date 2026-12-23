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

    /// Adds an empty deck, to be named on its tile. `nil` leaves it outside any folder.
    func createDeck(in folder: Folder.ID? = nil) -> Deck {
        let deck = Deck(
            title: Self.unusedTitle("untitled deck", among: decks.map(\.title)),
            painting: .standard(forDeckAt: decks.count),
            folderID: folder,
            cards: []
        )
        library.decks.append(deck)
        save()
        return deck
    }

    /// Adds an empty folder, to be named on its tile.
    func createFolder() -> Folder {
        let folder = Folder(title: Self.unusedTitle("untitled folder", among: folders.map(\.title)))
        library.folders.append(folder)
        save()
        return folder
    }

    /// Names a deck or folder. A blank name leaves it as it is.
    func rename(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        if let index = library.decks.firstIndex(where: { $0.id == id }) { library.decks[index].title = title }
        if let index = library.folders.firstIndex(where: { $0.id == id }) { library.folders[index].title = title }
        save()
    }

    /// Takes away a deck or folder that was made by mistake. One with anything in it stays.
    func discardIfEmpty(_ id: UUID) {
        guard deck(id)?.cards.isEmpty ?? true, !decks.contains(where: { $0.folderID == id }) else { return }
        library.decks.removeAll { $0.id == id }
        library.folders.removeAll { $0.id == id }
        save()
    }

    /// Numbers a name that's taken, as the Finder does: "untitled deck 2".
    private static func unusedTitle(_ title: String, among taken: [String]) -> String {
        func isTaken(_ title: String) -> Bool {
            taken.contains { $0.localizedCaseInsensitiveCompare(title) == .orderedSame }
        }
        guard isTaken(title) else { return title }
        var number = 2
        while isTaken("\(title) \(number)") { number += 1 }
        return "\(title) \(number)"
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
