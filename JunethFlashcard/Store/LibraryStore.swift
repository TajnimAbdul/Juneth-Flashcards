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
        library.tidyOrder()
    }

    static var defaultFileURL: URL {
        URL.applicationSupportDirectory.appending(path: "Juneth Flashcard/library.json")
    }

    // MARK: Lookup

    var decks: [Deck] { library.decks }
    var folders: [Folder] { library.folders }

    func decks(in folder: Folder) -> [Deck] { decks.filter { $0.folderID == folder.id } }

    /// What an open folder shows, or the home screen for `nil`, in the learner's order.
    func items(in folder: Folder.ID?) -> [LibraryItem] {
        let items = decks.filter { $0.folderID == folder }.map(LibraryItem.deck)
            + (folder == nil ? folders.map(LibraryItem.folder) : [])
        let places = Dictionary(uniqueKeysWithValues: library.order.enumerated().map { ($1, $0) })
        return items.sorted { places[$0.id, default: .max] < places[$1.id, default: .max] }
    }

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

    /// Saves what's written on one side of a card, without any blank lines at its ends.
    func write(_ blocks: [Block], on side: Card.Side, of id: Card.ID) {
        updateCards { card in
            if card.id == id { card[side] = blocks }
        }
        save()
    }

    func setStyle(_ style: CardStyle, forDeck id: Deck.ID) {
        guard let index = library.decks.firstIndex(where: { $0.id == id }) else { return }
        library.decks[index].style = style
        save()
    }

    /// Pass `nil` to go back to a painting that comes with the app.
    func setPainting(_ painting: Painting?, forDeck id: Deck.ID) {
        guard let index = library.decks.firstIndex(where: { $0.id == id }) else { return }
        library.decks[index].painting = painting ?? .standard(forDeckAt: index)
        save()
    }

    /// Adds an empty deck after the others, to be named on its tile. `nil` leaves it outside any folder.
    func createDeck(in folder: Folder.ID? = nil) -> Deck {
        let deck = Deck(
            title: Self.unusedTitle("untitled deck", among: decks.map(\.title)),
            painting: .standard(forDeckAt: decks.count),
            folderID: folder,
            cards: []
        )
        let last = items(in: folder).last { !$0.isFolder }?.id
        library.decks.append(deck)
        library.order.insert(deck.id, at: library.order.firstIndex { $0 == last }.map { $0 + 1 } ?? firstPlace(in: folder))
        save()
        return deck
    }

    /// Adds an empty folder, to be named on its tile.
    func createFolder() -> Folder {
        let folder = Folder(title: Self.unusedTitle("untitled folder", among: folders.map(\.title)))
        library.folders.append(folder)
        library.order.append(folder.id)
        save()
        return folder
    }

    private func firstPlace(in folder: Folder.ID?) -> Int {
        let first = items(in: folder).first?.id
        return library.order.firstIndex { $0 == first } ?? library.order.endIndex
    }

    /// Names a deck or folder. A blank name leaves it as it is.
    func rename(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        if let index = library.decks.firstIndex(where: { $0.id == id }) { library.decks[index].title = title }
        if let index = library.folders.firstIndex(where: { $0.id == id }) { library.folders[index].title = title }
        save()
    }

    /// Puts decks and folders that are shown together in a new order.
    func arrange(_ ids: [UUID]) {
        let moved = Set(ids)
        let places = library.order.indices.filter { moved.contains(library.order[$0]) }
        guard places.count == ids.count else { return }
        for (place, id) in zip(places, ids) { library.order[place] = id }
        save()
    }

    /// Moves a deck to the end of a folder, or of the home screen for `nil`.
    func moveDeck(_ id: Deck.ID, to folder: Folder.ID?) {
        guard let index = library.decks.firstIndex(where: { $0.id == id }) else { return }
        library.decks[index].folderID = folder
        library.order.removeAll { $0 == id }
        library.order.append(id)
        save()
    }

    /// Deletes a deck, or a folder along with every deck in it.
    func delete(_ id: UUID) {
        library.decks.removeAll { $0.id == id || $0.folderID == id }
        library.folders.removeAll { $0.id == id }
        library.tidyOrder()
        save()
    }

    /// Takes away a deck or folder that was made by mistake. One with anything in it stays.
    func discardIfEmpty(_ id: UUID) {
        guard deck(id)?.cards.isEmpty ?? true, !decks.contains(where: { $0.folderID == id }) else { return }
        delete(id)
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
        let card = Card(dueOn: today)
        library.decks[index].cards.append(card)
        save()
        return card.id
    }

    /// Moves a card within its deck, to where it was put in the study queue. The queue can be missing cards that
    /// were reviewed, and rating changes its order, so only this card is moved.
    func moveCard(_ id: Card.ID, asIn queue: [Card.ID]) {
        guard let index = library.decks.firstIndex(where: { $0.cards.contains { $0.id == id } }) else { return }
        let cards = library.decks[index].cards
        let order = cards.map(\.id).moving(id, asIn: queue)
        guard order != cards.map(\.id) else { return }
        let byID = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
        library.decks[index].cards = order.compactMap { byID[$0] }
        save()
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
            let library = try JSONDecoder().decode(Library.self, from: data)
            if Card.areOld(in: data) { keepCopy(of: url) }
            return library
        } catch {
            // Keep a file we can't read instead of overwriting it with the sample decks.
            let backup = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: backup)
            return nil
        }
    }

    /// Reading cards in their old form converts them, and the next save writes over the file. This keeps the
    /// original beside it.
    private static func keepCopy(of url: URL) {
        let copy = url.deletingPathExtension().appendingPathExtension("before-pages.json")
        try? FileManager.default.copyItem(at: url, to: copy)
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
