import Foundation
import Observation
import OSLog

/// Owns every deck, folder and study record, and saves them to disk after each change.
@Observable
final class LibraryStore {
    private(set) var library: Library

    /// What each card's schedule was before its latest ratings, oldest first. Lasts until the app quits.
    @ObservationIgnored private var pastSchedules: [Card.ID: [Card.Schedule]] = [:]
    /// The card that's open to be written on. It's up to the study screen to say.
    var cardBeingWritten: Card.ID?
    @ObservationIgnored private let histories: HistoryStore
    /// The images on cards.
    let pictures: PictureStore
    /// Everything said to the tutor and back.
    let chats: ChatStore
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let backups: BackupStore?
    /// Where backups are copied to as well, if the learner has chosen somewhere.
    let backupFolder: BackupFolder
    @ObservationIgnored private let settings: UserDefaults
    /// Called after a backup has been restored, for what doesn't read its settings each time.
    @ObservationIgnored var onRestore: () -> Void = {}
    @ObservationIgnored private var isQuitting = false
    @ObservationIgnored private let now: () -> Date
    /// The last day the screens were told about.
    @ObservationIgnored private var knownDay: Date
    @ObservationIgnored private let calendar = Calendar.current
    @ObservationIgnored private let logger = Logger(subsystem: "me.abdul.tajnim.JunethFlashcard", category: "Library")

    /// Pass `fileURL: nil` to keep the library in memory, as tests and previews do.
    init(fileURL: URL?, settings: UserDefaults = .standard, now: @escaping () -> Date = { .now }) {
        self.fileURL = fileURL
        self.now = now
        self.settings = settings
        backupFolder = BackupFolder(settings: settings)
        let history = fileURL?.deletingLastPathComponent().appending(path: "history")
        histories = HistoryStore(folder: history)
        pictures = PictureStore(folder: fileURL?.deletingLastPathComponent().appending(path: "images"))
        chats = ChatStore(folder: fileURL?.deletingLastPathComponent().appending(path: "chats"))
        backups = if let fileURL, let history { BackupStore(library: fileURL, history: history) } else { nil }
        let today = calendar.studyDay(for: now())
        knownDay = today
        library = Self.load(from: fileURL) ?? SampleLibrary.make(
            today: today,
            tomorrow: calendar.date(byAdding: .day, value: 1, to: today) ?? today
        )
        // Before anything changes. A file that couldn't be read has been moved, so it isn't backed up.
        backUpForToday()
        tidyUp()
        copyToFolder()
    }

    /// For a library that has just been read.
    private func tidyUp() {
        library.tidyOrder()
        // A card is deleted if it's left blank, unless the app didn't get to quit properly.
        for card in library.decks.flatMap(\.cards) where card.isBlank { putAwayBlank(card.id) }
        clearBin { daysLeft(for: $0) <= 0 }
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

    /// An image that's on any card, by the name of its file.
    func picture(_ file: String) -> Picture? {
        decks.lazy.flatMap(\.cards).flatMap { $0.front + $0.back }.compactMap(\.picture).first { $0.file == file }
    }

    func deck(containing id: Card.ID) -> Deck? { decks.first { $0.cards.contains { $0.id == id } } }

    // MARK: Today's review

    /// Always read from the clock. Whatever reads it is told by `noticeNewDay` when it changes.
    var today: Date {
        access(keyPath: \.today)
        return calendar.studyDay(for: now())
    }

    /// Keeps the screens up to date when the app is left open overnight. Looks at the clock as each minute starts,
    /// so a Mac that slept through the change, or had its clock set, soon catches up.
    func followDays() async {
        while !Task.isCancelled {
            noticeNewDay()
            let intoMinute = now().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)
            try? await Task.sleep(for: .seconds(60 - intoMinute))
        }
    }

    /// Redraws whatever goes by the day, if it has changed.
    func noticeNewDay() {
        let day = calendar.studyDay(for: now())
        guard day != knownDay else { return }
        backUpForToday()
        copyToFolder()
        withMutation(keyPath: \.today) { knownDay = day }
    }

    /// Today's review: every started card that's due, then new ones, oldest first, up to the day's limit.
    var dueCards: [Card] {
        let due = decks.flatMap(\.cards).filter { $0.dueOn <= today }
        return due.filter { !$0.isNew } + dueNewCards.prefix(newCardsLeft)
    }

    /// How many new cards are over the day's limit, and wait for another day.
    var heldBackCount: Int { heldBackCards.count }

    var heldBackCards: [Card] { Array(dueNewCards.dropFirst(newCardsLeft)) }

    /// Oldest first, so one big deck doesn't hold up the others. Those as old as each other stay in the learner's order.
    private var dueNewCards: [Card] {
        decks.flatMap(\.cards).filter { $0.isNew && $0.dueOn <= today }.sorted { $0.age < $1.age }
    }

    /// Every new card started today counts, in a review or a deck, and even if it's been deleted since.
    private var newCardsLeft: Int {
        let started = (decks.flatMap(\.cards) + library.bin.flatMap(\.cards)).count { card in
            card.startedOn.map { calendar.studyDay(for: $0) == today } ?? false
        }
        return newCardLimit.left(afterStarting: started)
    }

    var newCardLimit: NewCardLimit {
        get { library.newCardLimit }
        set {
            library.newCardLimit = newValue
            save()
        }
    }

    private var reviewedToday: [Card] {
        decks.flatMap(\.cards).filter { card in card.reviewedOn.map { calendar.studyDay(for: $0) == today } ?? false }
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

    /// False on a day with nothing to review.
    var canRestoreReview: Bool { !todaysCards.isEmpty }

    /// Reopens today's review. If every card was already done, today's cards become due again.
    func restoreReview() {
        library.log.finishedDay = nil
        if dueCards.isEmpty {
            let ids = Set(reviewedToday.map(\.id))
            updateCards { card in
                guard ids.contains(card.id) else { return }
                card.dueOn = today
                card.reviewedOn = nil
            }
        }
        save()
    }

    /// Records a rating. A card that `comesBack` in this session stays due today, in case the learner leaves before
    /// it does. FSRS decides when any other is due.
    func recordReview(of id: Card.ID, rating: Rating, comesBack: Bool) {
        updateCards { card in
            guard card.id == id else { return }
            pastSchedules[id, default: []].append(card.schedule)
            card.review(rating, comesBack: comesBack, at: now(), calendar: calendar)
        }
        library.log.studiedDays.insert(key(for: today))
        save()
    }

    /// Takes back a card's last rating, as if it had never been given. The day still counts as studied.
    func undoReview(of id: Card.ID) {
        guard let schedule = pastSchedules[id]?.popLast() else { return }
        updateCards { card in
            if card.id == id { card.schedule = schedule }
        }
        save()
    }

    /// How long ago something was, in days.
    func days(since date: Date) -> Double { max(0, now().timeIntervalSince(date) / 86_400) }

    /// How many days until a card is due. Zero or less if it already is.
    func daysUntilDue(_ id: Card.ID) -> Int? {
        card(id).flatMap { calendar.dateComponents([.day], from: today, to: $0.dueOn).day }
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
        guard var text = card(id)?.text else { return }
        text[side] = blocks
        write(text, of: id, by: .you)
    }

    /// Saves both sides of a card, and records what changed in its history. Nothing happens if nothing did.
    func write(_ text: CardText, of id: Card.ID, by author: CardHistory.Author, restoring origin: CardHistory.Origin? = nil) {
        guard let deck = library.decks.firstIndex(where: { $0.cards.contains { $0.id == id } }),
              let index = library.decks[deck].cards.firstIndex(where: { $0.id == id }) else { return }
        let old = library.decks[deck].cards[index]
        var card = old
        card.text = text
        guard !card.text.isSame(as: old.text) else { return }
        card.revision += 1
        library.decks[deck].cards[index] = card
        save()
        // Last, as the history can catch up with the card, but not the other way round.
        record(card.text, on: old, by: author, restoring: origin)
    }

    private func record(_ text: CardText, on old: Card, by author: CardHistory.Author, restoring origin: CardHistory.Origin? = nil) {
        var history = histories[old.id] ?? CardHistory()
        history.record(from: old.text, to: text, by: author, at: now(), restoring: origin, earliest: old.earliest)
        histories.save(history, for: old.id)
    }

    /// A card's versions, newest first. One that's never been changed since histories were kept has only what's on it.
    func versions(of id: Card.ID) -> [CardHistory.Entry] {
        guard let card = card(id) else { return [] }
        var history = histories[id] ?? CardHistory()
        // The card is always right, so what the history missed is shown as it will be recorded.
        history.catchUp(with: card.text, at: now(), earliest: card.earliest)
        return history.entries
    }

    /// Writes an old version on the card again. The schedule stays as it is.
    func restore(_ version: CardHistory.Entry, on id: Card.ID) {
        write(version.text, of: id, by: .you, restoring: .init(id: version.id, date: version.date))
    }

    /// The settings' own deck, which isn't among the others.
    var settingsDeck: Deck { library.settingsDeck.deck }

    /// How much of the painting behind the settings shows.
    var settingsReveal: Double {
        get { library.settingsDeck.reveal }
        set {
            library.settingsDeck.reveal = min(1, max(0, newValue))
            save()
        }
    }

    func setStyle(_ style: CardStyle, forDeck id: Deck.ID) {
        if id == Deck.settingsID {
            library.settingsDeck.style = style
            return save()
        }
        guard let index = library.decks.firstIndex(where: { $0.id == id }) else { return }
        library.decks[index].style = style
        save()
    }

    /// Pass `nil` to go back to the plain backdrop.
    func setPainting(_ painting: Artwork?, forDeck id: Deck.ID) {
        if id == Deck.settingsID {
            library.settingsDeck.painting = painting
            return save()
        }
        guard let index = library.decks.firstIndex(where: { $0.id == id }) else { return }
        library.decks[index].painting = painting
        save()
    }

    /// Adds an empty deck after the others, to be named on its tile. `nil` leaves it outside any folder.
    func createDeck(_ title: String? = nil, in folder: Folder.ID? = nil) -> Deck {
        let deck = Deck(
            title: title ?? Self.unusedTitle("untitled deck", among: decks.map(\.title)),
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
    func createFolder(_ title: String? = nil) -> Folder {
        let folder = Folder(title: title ?? Self.unusedTitle("untitled folder", among: folders.map(\.title)))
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

    /// Moves a deck to the bin, or a folder along with every deck in it.
    func delete(_ id: UUID) {
        let place = library.order.firstIndex(of: id) ?? library.order.endIndex
        if let deck = deck(id) {
            bin(.deck(deck), from: place)
        } else if let folder = folders.first(where: { $0.id == id }) {
            let decks = items(in: id).compactMap { if case .deck(let deck) = $0 { deck } else { nil } }
            bin(.folder(folder, decks: decks), from: place)
        }
        remove(id)
    }

    private func remove(_ id: UUID) {
        library.decks.removeAll { $0.id == id || $0.folderID == id }
        library.folders.removeAll { $0.id == id }
        library.tidyOrder()
        save()
    }

    /// Takes away a deck or folder that was made by mistake. One with anything in it stays.
    func discardIfEmpty(_ id: UUID) {
        guard deck(id)?.cards.isEmpty ?? true, !decks.contains(where: { $0.folderID == id }) else { return }
        remove(id)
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
        let card = Card(dueOn: today, createdOn: now())
        library.decks[index].cards.append(card)
        save()
        return card.id
    }

    /// Adds cards that Claude or the tutor has written to the end of a deck.
    /// - Parameter names: Their titles, in the same order. Empty if none has one.
    func addCards(_ texts: [CardText], names: [String?] = [], toDeck id: Deck.ID, by author: CardHistory.Author = .claude) -> [Card.ID] {
        guard let index = library.decks.firstIndex(where: { $0.id == id }) else { return [] }
        let blanks = texts.map { _ in Card(dueOn: today, createdOn: now()) }
        let cards = zip(blanks, texts).enumerated().map { index, new in
            var card = new.0
            card.text = new.1
            if names.indices.contains(index) { card.name = Self.tidy(names[index]) }
            card.revision = 1
            return card
        }
        library.decks[index].cards += cards
        save()
        for (blank, card) in zip(blanks, cards) { record(card.text, on: blank, by: author) }
        return cards.map(\.id)
    }

    /// Gives cards their titles. A blank one takes the title away, and the card goes by its question again.
    func setNames(_ names: [Card.ID: String]) {
        let old = library
        updateCards { card in
            if let name = names[card.id] { card.name = Self.tidy(name) }
        }
        if library != old { save() }
    }

    /// On one line. `nil` if nothing is left.
    private static func tidy(_ name: String?) -> String? {
        let words = (name ?? "").split(whereSeparator: \.isWhitespace)
        return words.isEmpty ? nil : words.joined(separator: " ")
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

    /// Moves a card to the bin. A blank one isn't worth keeping.
    func deleteCard(_ id: Card.ID) {
        guard let index = library.decks.firstIndex(where: { $0.cards.contains { $0.id == id } }),
              let place = library.decks[index].cards.firstIndex(where: { $0.id == id }) else { return }
        guard !library.decks[index].cards[place].isBlank else { return putAwayBlank(id) }
        let card = library.decks[index].cards.remove(at: place)
        var deck = library.decks[index]
        deck.cards = []
        bin(.card(card, deck: deck), from: place)
        save()
    }

    /// Deletes a card with nothing on it. If there used to be, it goes to the bin with that back on it.
    private func putAwayBlank(_ id: Card.ID) {
        if let writing = histories[id]?.lastWriting {
            write(writing, of: id, by: .you)
            deleteCard(id)
        } else {
            for deck in library.decks.indices { library.decks[deck].cards.removeAll { $0.id == id } }
            histories.forget([id])
            chats.forget(cards: [id])
            save()
        }
    }

    // MARK: The tutor's memory bank

    var memoryBank: MemoryBank { MemoryBank(topics: library.topics, cards: decks.flatMap(\.cards), now: now(), calendar: calendar) }

    /// Which topics have been merged into which others since the app was opened, as a chat can still go by the old ID.
    @ObservationIgnored private var merged: [Topic.ID: Topic.ID] = [:]

    func topic(_ id: Topic.ID) -> Topic? { library.topics.first { $0.id == id } ?? merged[id].flatMap(topic) }

    /// The most alike first. Every one for no text.
    func topics(like text: String) -> [Topic] {
        guard !Topic.words(in: text).isEmpty else { return library.topics }
        return library.topics.map { ($0, $0.likeness(to: text)) }.filter { $0.1 >= 0.5 }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    func knownTopic(named name: String) -> Topic? { library.topics.first { $0.isSame(as: name) } }

    /// The topic with this name. One is made if there's none, but never a second one for the same thing.
    func topic(named name: String) -> Topic { topic(named: name, or: nil) }

    /// - Parameter otherNames: What a new one is called too.
    func topic(named name: String, or otherNames: [String]?) -> Topic {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let known = knownTopic(named: name) { return known }
        let topic = Topic(name: name, otherNames: otherNames)
        library.topics.append(topic)
        return topic
    }

    func setPrerequisites(_ prerequisites: [Prerequisite], of id: Card.ID) {
        // A card can't need itself, nor what it teaches.
        var seen = itself(id)
        updateCards { card in
            if card.id == id { card.prerequisites = prerequisites.filter { seen.insert($0).inserted } }
        }
        tidyTopics()
        save()
    }

    private func itself(_ id: Card.ID) -> Set<Prerequisite> {
        Set([.card(id)] + library.topics.filter { $0.cardID == id }.map { .topic($0.id) })
    }

    /// Records an answer about a topic, and returns it with what was expected.
    @discardableResult
    func record(_ grade: Topic.Grade, for id: Topic.ID) -> Topic? {
        guard let index = library.topics.firstIndex(where: { $0.id == id }) else { return nil }
        library.topics[index].record(grade, on: now())
        save()
        return library.topics[index]
    }

    /// Notes that a question showed they may not know it.
    func noteGap(in id: Topic.ID) {
        guard let index = library.topics.firstIndex(where: { $0.id == id }) else { return }
        library.topics[index].askedOn = now()
        save()
    }

    /// What the learner says goes, until they're next tested on it.
    func setKnown(_ isKnown: Bool, topic id: Topic.ID) {
        guard let index = library.topics.firstIndex(where: { $0.id == id }) else { return }
        library.topics[index].statement = .init(isKnown: isKnown, date: now())
        save()
    }

    /// From the card's first rating on, how well it's known is how well the topic is.
    func give(_ topic: Topic.ID, card: Card.ID) {
        guard let index = library.topics.firstIndex(where: { $0.id == topic }), self.card(card) != nil else { return }
        library.topics[index].cardID = card
        let itself = itself(card)
        updateCards { if $0.id == card { $0.prerequisites?.removeAll(where: itself.contains) } }
        save()
    }

    /// Makes one topic of two that are the same, with the results of both. Two that are taught by a card each stay apart.
    func merge(_ one: Topic.ID, _ other: Topic.ID) {
        guard let one = topic(one), let other = topic(other), one.id != other.id else { return }
        let bank = memoryBank, cards = [one, other].map { bank.card(for: $0) }
        if let first = cards[0], let second = cards[1], first.id != second.id { return }
        // One with a card stays, then the one that more is known about.
        let isOtherKept = cards[0] == nil && (cards[1] != nil || other.results.count > one.results.count)
        var kept = isOtherKept ? other : one
        let gone = isOtherKept ? one : other
        kept.absorb(gone)
        guard let index = library.topics.firstIndex(where: { $0.id == kept.id }) else { return }
        library.topics[index] = kept
        library.topics.removeAll { $0.id == gone.id }
        (merged[gone.id], merged[kept.id]) = (kept.id, nil)
        func update(_ card: inout Card) {
            guard card.prerequisites?.contains(.topic(gone.id)) == true else { return }
            var seen: Set<Prerequisite> = []
            card.prerequisites = card.prerequisites?.map { $0 == .topic(gone.id) ? .topic(kept.id) : $0 }.filter { seen.insert($0).inserted }
        }
        updateCards(update)
        for item in library.bin.indices { library.bin[item].updateCards(update) }
        save()
    }

    /// Lets go of topics that nothing needs and nothing is known about.
    private func tidyTopics() {
        let needed = Set((decks.flatMap(\.cards) + library.bin.flatMap(\.cards)).flatMap { $0.prerequisites ?? [] })
        library.topics.removeAll { $0.results.isEmpty && $0.statement == nil && $0.askedOn == nil && $0.cardID == nil && !needed.contains(.topic($0.id)) }
    }

    // MARK: Undoing what the tutor did

    /// How something that the tutor changed is now.
    enum Standing {
        case asLeft
        /// The learner has changed it since, or rated it, so it stays as it is.
        case changed
        /// There's nothing left of it to undo.
        case gone
    }

    func standing(of change: LibraryChange) -> Standing {
        switch change {
        case .madeCard(let id, let made):
            guard let card = card(id) else { return .gone }
            // Its title can have come later, along with its prerequisites.
            let isAsMade = card.isNew && cardBeingWritten != id && card.text.isSame(as: made.text) && (made.name == nil || made.name == card.name)
            return isAsMade ? .asLeft : .changed
        case .editedCard(let id, let from, let to):
            // One that it deleted afterwards comes back first.
            guard let card = card(id) ?? library.bin.lazy.flatMap(\.cards).first(where: { $0.id == id }) else { return .gone }
            guard cardBeingWritten != id else { return .changed }
            let isAsLeft = !from.text.isSame(as: to.text) && card.text.isSame(as: to.text)
                || from.name != to.name && card.name == to.name
                || from.prerequisites != to.prerequisites && card.prerequisites == to.prerequisites
            return isAsLeft ? .asLeft : .changed
        case .madeDeck(let id, let title):
            guard let deck = deck(id) else { return .gone }
            return deck.title == title ? .asLeft : .changed
        case .madeFolder(let id, let title):
            guard let folder = folders.first(where: { $0.id == id }) else { return .gone }
            return folder.title == title ? .asLeft : .changed
        case .deleted(let id, _): return library.bin.contains { $0.id == id } ? .asLeft : .gone
        case .noted(let id, let name, _, let to):
            guard let topic = library.topics.first(where: { $0.id == id }) else { return to == nil && knownTopic(named: name) == nil ? .asLeft : .gone }
            guard let to else { return .gone }
            return topic.isAsKnown(as: to) ? .asLeft : .changed
        }
    }

    /// Puts back what the tutor changed, unless the learner has changed it since. Cards that it made go to the bin.
    /// - Parameter changes: They should be `combined`.
    /// - Returns: What's still there.
    func undo(_ changes: [LibraryChange]) -> [LibraryChange] {
        var left: [LibraryChange] = []
        func each(_ undo: (LibraryChange) -> Bool?) {
            for change in changes {
                guard standing(of: change) != .gone, let isDone = undo(change) else { continue }
                if !isDone { left.append(change) }
            }
        }
        // First, as some of the rest can be about cards in them.
        each { change in
            guard case .deleted(let id, _) = change else { return nil }
            restore(id)
            return true
        }
        each { change in
            guard case .editedCard(let id, let from, let to) = change else { return nil }
            guard standing(of: change) == .asLeft, let card = card(id) else { return false }
            if card.name == to.name, from.name != to.name { setNames([id: from.name ?? ""]) }
            if card.prerequisites == to.prerequisites, from.prerequisites != to.prerequisites {
                updateCards { if $0.id == id { $0.prerequisites = from.prerequisites } }
                save()
            }
            guard !from.text.isSame(as: to.text) else { return true }
            guard card.text.isSame(as: to.text) else { return false }
            write(from.text, of: id, by: .you)
            return true
        }
        each { change in
            guard case .madeCard(let id, _) = change else { return nil }
            guard standing(of: change) == .asLeft else { return false }
            deleteCard(id)
            return true
        }
        // One that something has been put in since stays.
        each { change in
            guard case .madeDeck(let id, _) = change else { return nil }
            guard standing(of: change) == .asLeft else { return false }
            discardIfEmpty(id)
            return deck(id) == nil
        }
        each { change in
            guard case .madeFolder(let id, _) = change else { return nil }
            guard standing(of: change) == .asLeft else { return false }
            discardIfEmpty(id)
            return !folders.contains { $0.id == id }
        }
        each { change in
            guard case .noted(let id, _, let from, _) = change else { return nil }
            guard standing(of: change) == .asLeft else { return false }
            put(from, asTopic: id)
            return true
        }
        return left
    }

    /// Puts what's known about a topic back to how it was. Its names stay, as they can only have got better.
    private func put(_ topic: Topic?, asTopic id: Topic.ID) {
        let index = library.topics.firstIndex { $0.id == id }
        if let topic {
            if let index { library.topics[index].know(as: topic) } else { library.topics.append(topic) }
        } else if let index {
            let isNeeded = (decks.flatMap(\.cards) + library.bin.flatMap(\.cards)).contains { $0.prerequisites?.contains(.topic(id)) == true }
            if isNeeded { library.topics[index].know(as: nil) } else { library.topics.remove(at: index) }
        }
        save()
    }

    // MARK: Recently deleted

    /// Newest first.
    var binnedItems: [BinnedItem] { library.bin.filter { daysLeft(for: $0) > 0 } }

    /// Counts today, so something just deleted has them all.
    func daysLeft(for item: BinnedItem) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.studyDay(for: item.deletedOn), to: today).day ?? 0
        return BinnedItem.daysKept - days
    }

    private func bin(_ content: BinnedItem.Content, from place: Int) {
        clearBin { daysLeft(for: $0) <= 0 }
        library.bin.insert(BinnedItem(content: content, deletedOn: now(), place: place), at: 0)
    }

    /// Puts something back where it was. If what it was in has gone too, a deck goes on the home screen, and a card
    /// brings back its deck with only itself in it.
    func restore(_ id: BinnedItem.ID) {
        guard let index = library.bin.firstIndex(where: { $0.id == id }) else { return }
        let item = library.bin.remove(at: index)
        switch item.content {
        case .deck(let deck):
            putBack(deck, at: item.place)
        case .folder(let folder, let decks):
            library.folders.append(folder)
            library.order.insert(folder.id, at: min(item.place, library.order.count))
            for (offset, deck) in decks.enumerated() { putBack(deck, at: item.place + 1 + offset) }
        case .card(let card, let deck):
            putBack(deck, at: library.order.endIndex)
            guard let index = library.decks.firstIndex(where: { $0.id == deck.id }) else { break }
            library.decks[index].cards.insert(card, at: min(item.place, library.decks[index].cards.count))
        }
        save()
    }

    /// One of its cards may have brought the deck back already. Then only the rest of its cards are added.
    private func putBack(_ deck: Deck, at place: Int) {
        if let index = library.decks.firstIndex(where: { $0.id == deck.id }) {
            let returning = Set(deck.cards.map(\.id))
            library.decks[index].cards = deck.cards + library.decks[index].cards.filter { !returning.contains($0.id) }
            return
        }
        var deck = deck
        if !folders.contains(where: { $0.id == deck.folderID }) { deck.folderID = nil }
        library.decks.append(deck)
        library.order.insert(deck.id, at: min(place, library.order.count))
    }

    /// Deletes something in the bin for good.
    func discard(_ id: BinnedItem.ID) {
        clearBin { $0.id == id }
        save()
    }

    func emptyBin() {
        clearBin { _ in true }
        save()
    }

    /// Deletes things in the bin for good, along with the histories of their cards.
    private func clearBin(where isOver: (BinnedItem) -> Bool) {
        let gone = library.bin.filter(isOver)
        guard !gone.isEmpty else { return }
        library.bin.removeAll(where: isOver)
        let kept = Set((decks.flatMap(\.cards) + library.bin.flatMap(\.cards)).map(\.id))
        let lost = gone.flatMap(\.cards).map(\.id).filter { !kept.contains($0) }
        histories.forget(lost)
        chats.forget(cards: lost)
    }

    private func updateCards(_ change: (inout Card) -> Void) {
        for deck in library.decks.indices {
            for card in library.decks[deck].cards.indices { change(&library.decks[deck].cards[card]) }
        }
    }

    // MARK: Backups

    private func backUpForToday() {
        do {
            let isMade = try backups?.makeDaily(at: now(), settings: BackedUpSettings(from: settings), calendar: calendar)
            // Once a day too, as letting go of old backups is when an image can go.
            if isMade == true, let images = pictures.folder {
                Task.detached(priority: .utility) { PictureStore.tidyUp(images, namedIn: images.deletingLastPathComponent()) }
            }
        } catch {
            logger.error("Could not back up the library: \(error.localizedDescription)")
        }
    }

    /// Starts copying backups to a folder, beginning with how things are now.
    func chooseBackupFolder(_ url: URL) throws {
        try backupFolder.choose(url)
        copyToFolder()
    }

    /// Copies how things are now to the learner's folder, in place of today's earlier copy.
    private func copyToFolder() {
        guard let backup = makeCopy() else { return }
        let folder = backupFolder, calendar = calendar, pictures = pictures.folder
        if isQuitting {
            // One that doesn't answer isn't asked again.
            isQuitting = folder.copyNow(backup, pictures: pictures, calendar: calendar)
        } else {
            Task { await folder.copy(backup, pictures: pictures, calendar: calendar) }
        }
    }

    /// A backup in a temporary folder, so it can be sent off while the library goes on changing. `nil` if there's
    /// nowhere to send it, or nothing has been saved yet.
    private func makeCopy() -> Backup? {
        guard backupFolder.isChosen, let backups, let fileURL, FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            return try backups.make(at: now(), settings: BackedUpSettings(from: settings), in: folder)
        } catch {
            logger.error("Could not copy the library: \(error.localizedDescription)")
            return nil
        }
    }

    /// Makes a last copy. Screens save what's being written as the app quits, and may do so after this, so until then
    /// every save makes another.
    func prepareToQuit() {
        isQuitting = true
        copyToFolder()
    }

    /// Backups from other Macs, out of the learner's folder, and how many of them couldn't be read.
    func backupsFromOtherMacs() async -> (backups: [BackupSummary], unreadable: Int) { await backupFolder.fromOtherMacs() }

    /// This Mac's own, newest first, without any that can't be read. They're read away from the main thread, as there
    /// can be dozens.
    func backupSummaries() async -> [BackupSummary] {
        guard let backups else { return [] }
        return await Task.detached { backups.all.compactMap { BackupSummary($0) } }.value
    }

    /// One from another Mac is brought over first.
    func restore(_ summary: BackupSummary) async throws {
        guard summary.mac != nil else { return try restore(summary.backup) }
        let backup = try await backupFolder.fetch(summary.backup)
        defer { try? FileManager.default.removeItem(at: backup.folder.deletingLastPathComponent()) }
        try restore(backup)
    }

    /// Puts everything back to how it was in a backup, after making one of how it is now. If it can't, it throws, and
    /// everything stays as it was.
    func restore(_ backup: Backup) throws {
        guard let backups else { return }
        var restored = try backup.read()
        // What was in the bin has as many days left as it had then.
        let elapsed = now().timeIntervalSince(backup.date)
        for index in restored.bin.indices { restored.bin[index].deletedOn += elapsed }

        try pictures.takeIn(backup.pictures)
        // The library is only on disk once something in it has changed.
        try write(library)
        let current = try backups.make(at: now(), settings: BackedUpSettings(from: settings), restored: backup.date)
        do {
            try histories.replaceAll(with: backup.history)
            try chats.replaceAll(with: backup.chats)
            try write(restored)
        } catch {
            try? histories.replaceAll(with: current.history)
            try? chats.replaceAll(with: current.chats)
            throw error
        }
        library = restored
        pastSchedules = [:]
        backup.settings?.apply(to: settings)
        onRestore()
        tidyUp()
        copyToFolder()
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
        do {
            try write(library)
        } catch {
            logger.error("Could not save the library: \(error.localizedDescription)")
        }
        if isQuitting { copyToFolder() }
    }

    private func write(_ library: Library) throws {
        guard let fileURL else { return }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(library).write(to: fileURL, options: .atomic)
    }
}
