import Foundation

/// A deck's colour and font choices, shared by all its cards. A `nil` colour follows the app's light or dark default.
nonisolated struct CardStyle: Codable, Hashable, Sendable {
    var card: RGB?
    /// `nil` is the light or dark default that reads better on the card.
    var font: RGB?
    var canvas: RGB?
    /// `nil` is the default look: serif on the study card, and the design's mix of fonts on the home screen.
    var typeface: Typeface?
}

nonisolated struct Card: Codable, Identifiable, Hashable, Sendable {
    /// Each side is a small page, written as blocks.
    enum Side: String, Codable, CaseIterable, Sendable { case front, back }

    var id = UUID()
    /// Its title, which says what it's about without being the question. The learner or the AI gives it one, and until then
    /// it goes by its question.
    var name: String?
    /// Both sides always start with a title, and have no other. On a blank one, that's all there is.
    private(set) var front = [Block(.title)]
    private(set) var back = [Block(.title)]
    var mastery = Mastery(level: 0)
    /// The day of study it should be reviewed on, as in `Calendar.studyDay`.
    var dueOn: Date
    /// When it was last finished with for the day.
    var reviewedOn: Date?
    /// `nil` until its first review with FSRS.
    var memory: Memory?
    /// Every rating it's been given, oldest first.
    var reviews: [Review] = []
    /// When it was made. Cards from before this was saved have none.
    var createdOn: Date?
    /// When it was given its first ever rating. Cards rated before this was saved have none.
    var startedOn: Date?
    /// Goes up each time something else is written on it.
    var revision = 0
    /// What to know before it makes sense. `nil` until the tutor or the learner has worked that out.
    var prerequisites: [Prerequisite]?

    var title: String { name ?? question }

    /// The first line of its front.
    var question: String {
        if let line = front.firstLine { return line.string.trimmingCharacters(in: .whitespacesAndNewlines) }
        return switch front.first(where: \.kind.isMedia)?.kind {
        case .image: "Image"
        case .video: "Video"
        default: "New card"
        }
    }

    /// The title with its equations.
    var richTitle: RichText {
        name == nil ? front.firstLine ?? RichText(title) : RichText(title)
    }

    /// The title in words, where equations can't be drawn.
    var plainTitle: String {
        let title = richTitle
        return title.hasEquation ? title.spoken : self.title
    }

    /// True until its first rating. Cards rated before FSRS have no log of it, but their mastery or date shows it.
    var isNew: Bool { startedOn == nil && reviews.isEmpty && reviewedOn == nil && mastery.level == 0 }

    /// Sorts new cards by age. One with no date was first due on the day it was made.
    var age: Date { createdOn ?? dueOn }

    /// The furthest back it's known to have been there.
    var earliest: Date { createdOn ?? reviews.first?.date ?? startedOn ?? reviewedOn ?? dueOn }

    /// True until something is written on either side.
    var isBlank: Bool { (name ?? "").isEmpty && front.isBlank && back.isBlank }

    subscript(side: Side) -> [Block] {
        get { side == .front ? front : back }
        set {
            let blocks = newValue.trimmed.titled
            if side == .front { front = blocks } else { back = blocks }
        }
    }
}

nonisolated extension Card {
    /// Everything a rating changes, so that it can be taken back.
    struct Schedule: Hashable, Sendable {
        var mastery: Mastery
        var dueOn: Date
        var reviewedOn: Date?
        var memory: Memory?
        var reviews: [Review]
        var startedOn: Date?
    }

    var schedule: Schedule {
        get { Schedule(mastery: mastery, dueOn: dueOn, reviewedOn: reviewedOn, memory: memory, reviews: reviews, startedOn: startedOn) }
        set {
            (mastery, dueOn, reviewedOn) = (newValue.mastery, newValue.dueOn, newValue.reviewedOn)
            (memory, reviews, startedOn) = (newValue.memory, newValue.reviews, newValue.startedOn)
        }
    }

    /// The most days a card is put off for, so that none goes unseen for most of a university year.
    static let longestWait = 60.0
    /// The same for a new card's first rating.
    private static let longestFirstWait = 14.0

    /// Takes in a rating and works out from FSRS when the card should come back: today if it `comesBack` in this
    /// session, and otherwise tomorrow at the soonest. A new card found easy waits `longestFirstWait` at most, as
    /// one hasty press would hide it for 54 days.
    mutating func review(_ rating: Rating, comesBack: Bool, at now: Date, calendar: Calendar) {
        if isNew { startedOn = now }
        let last = reviews.last?.date ?? reviewedOn
        let days = last.map { now.timeIntervalSince($0) / 86_400 } ?? 1
        let previous = memory ?? mastery.memory
        let next = FSRS.memory(after: rating, days: days, from: previous)
        memory = next
        reviews.append(Review(date: now, rating: rating))

        let today = calendar.studyDay(for: now)
        if comesBack {
            mastery = Mastery(stability: next.stability)
            dueOn = today
        } else {
            let longest = previous == nil ? Self.longestFirstWait : Self.longestWait
            let wait = min(longest, max(1, FSRS.interval(for: next).rounded()))
            // Done for the day, so some of the painting shows even if it was forgotten a moment ago.
            mastery = Mastery(stability: max(1, next.stability))
            dueOn = calendar.date(byAdding: .day, value: Int(wait), to: today) ?? today
            reviewedOn = now
        }
    }
}

/// Cards used to have a fixed set of texts instead of pages.
nonisolated extension Card {
    private enum OldKeys: String, CodingKey { case question, code, hint, answer, detail, note }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let name = try container.decodeIfPresent(String.self, forKey: .name)
        let mastery = try container.decode(Mastery.self, forKey: .mastery)
        let dueOn = try container.decode(Date.self, forKey: .dueOn)
        let reviewedOn = try container.decodeIfPresent(Date.self, forKey: .reviewedOn)
        if let front = try container.decodeIfPresent([Block].self, forKey: .front) {
            let back = try container.decode([Block].self, forKey: .back)
            self.init(id: id, name: name, mastery: mastery, dueOn: dueOn, reviewedOn: reviewedOn)
            self[.front] = front
            self[.back] = back
            // Cards reviewed before FSRS have neither.
            memory = try container.decodeIfPresent(Memory.self, forKey: .memory)
            reviews = try container.decodeIfPresent([Review].self, forKey: .reviews) ?? []
            createdOn = try container.decodeIfPresent(Date.self, forKey: .createdOn)
            startedOn = try container.decodeIfPresent(Date.self, forKey: .startedOn)
            revision = try container.decodeIfPresent(Int.self, forKey: .revision) ?? 0
            prerequisites = try container.decodeIfPresent([Prerequisite].self, forKey: .prerequisites)
        } else {
            let old = try decoder.container(keyedBy: OldKeys.self)
            self.init(
                id: id, name: name,
                question: try old.decode(String.self, forKey: .question),
                code: try old.decodeIfPresent(String.self, forKey: .code),
                hint: try old.decodeIfPresent(String.self, forKey: .hint),
                answer: try old.decode(String.self, forKey: .answer),
                detail: try old.decodeIfPresent(String.self, forKey: .detail),
                note: try old.decodeIfPresent(String.self, forKey: .note),
                mastery: mastery, dueOn: dueOn, reviewedOn: reviewedOn
            )
        }
    }

    init(
        id: UUID = UUID(), name: String? = nil,
        question: String, code: String? = nil, hint: String? = nil,
        answer: String, detail: String? = nil, note: String? = nil,
        mastery: Mastery = Mastery(level: 0), dueOn: Date, reviewedOn: Date? = nil
    ) {
        self.init(id: id, name: name, mastery: mastery, dueOn: dueOn, reviewedOn: reviewedOn)
        self[.front] = [Block(.title, question)] + [code.map { Block(.code, $0) }, hint.map { Block(.body, $0) }].compactMap { $0 }
        self[.back] = [Block(.title, answer)]
            + [detail.map { Block(.body, $0) }, note.map { Block(.body, $0, decoration: .block) }].compactMap { $0 }
    }

    /// Whether a saved library still has cards in the old form.
    static func areOld(in data: Data) -> Bool {
        struct OldCard: Decodable { var question: String? }
        struct OldDeck: Decodable { var cards: [OldCard] }
        struct OldLibrary: Decodable { var decks: [OldDeck] }
        let library = try? JSONDecoder().decode(OldLibrary.self, from: data)
        return library?.decks.contains { $0.cards.contains { $0.question != nil } } ?? false
    }
}

nonisolated struct Deck: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
    /// What its cards reveal as they're learned. `nil` is a plain backdrop, light or dark like the app.
    var painting: Artwork?
    var style = CardStyle()
    var folderID: UUID?
    var cards: [Card]

    /// Average share of the painting revealed across the deck.
    var progress: Double {
        cards.isEmpty ? 0 : cards.map(\.mastery.progress).reduce(0, +) / Double(cards.count)
    }
}

nonisolated extension Deck {
    private struct StyledCard: Decodable { var style: CardStyle? }

    /// Paintings used to come with the app too, and were saved as a name. Those decks are plain now.
    private struct SavedPainting: Decodable {
        let artwork: Artwork?

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            artwork = (try? container.decode(String.self)) == nil ? try container.decode(Artwork.self) : nil
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        painting = try container.decodeIfPresent(SavedPainting.self, forKey: .painting)?.artwork
        folderID = try container.decodeIfPresent(UUID.self, forKey: .folderID)
        cards = try container.decode([Card].self, forKey: .cards)
        if let saved = try container.decodeIfPresent(CardStyle.self, forKey: .style) {
            style = saved
        } else {
            // Each card used to have a style of its own. The first one that was changed becomes the deck's.
            let styles = try container.decode([StyledCard].self, forKey: .cards).compactMap(\.style)
            style = styles.first { $0 != CardStyle() } ?? CardStyle()
        }
    }
}

nonisolated struct Folder: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
}

/// What the learner did on which day. Days are keyed as `yyyy-MM-dd`.
nonisolated struct StudyLog: Codable, Hashable, Sendable {
    var studiedDays: Set<String> = []
    var secondsByDay: [String: Double] = [:]
    /// Set when the learner ends a day's review early.
    var finishedDay: String?
}

nonisolated struct Library: Codable, Hashable, Sendable {
    var decks: [Deck]
    var folders: [Folder]
    var log = StudyLog()
    /// Every deck and folder, in the order they're shown on the home screen and inside folders.
    var order: [UUID] = []
    /// What was deleted lately, newest first.
    var bin: [BinnedItem] = []
    var newCardLimit = NewCardLimit.standard
    /// What the tutor has found out about things that have no card.
    var topics: [Topic] = []
    var settingsDeck = SettingsDeck()

    /// Leaves out anything that's gone, and puts what's missing at the end.
    mutating func tidyOrder() {
        let ids = decks.map(\.id) + folders.map(\.id)
        let known = Set(ids), listed = Set(order)
        order = order.filter(known.contains) + ids.filter { !listed.contains($0) }
    }
}

nonisolated extension Library {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        decks = try container.decode([Deck].self, forKey: .decks)
        folders = try container.decode([Folder].self, forKey: .folders)
        log = try container.decode(StudyLog.self, forKey: .log)
        // Libraries saved before tiles could be moved have none.
        order = try container.decodeIfPresent([UUID].self, forKey: .order) ?? []
        // Deleting used to be for good.
        bin = try container.decodeIfPresent([BinnedItem].self, forKey: .bin) ?? []
        newCardLimit = try container.decodeIfPresent(NewCardLimit.self, forKey: .newCardLimit) ?? .standard
        topics = try container.decodeIfPresent([Topic].self, forKey: .topics) ?? []
        settingsDeck = try container.decodeIfPresent(SettingsDeck.self, forKey: .settingsDeck) ?? SettingsDeck()
    }
}

/// A tile on the home screen.
nonisolated enum LibraryItem: Identifiable, Hashable, Sendable {
    case deck(Deck)
    case folder(Folder)

    var id: UUID {
        switch self {
        case .deck(let deck): deck.id
        case .folder(let folder): folder.id
        }
    }

    var title: String {
        switch self {
        case .deck(let deck): deck.title
        case .folder(let folder): folder.title
        }
    }

    var isFolder: Bool { if case .folder = self { true } else { false } }
}
