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
    var id = UUID()
    /// A short name. Cards written by hand have none and go by their question.
    var name: String?
    var question: String
    var code: String?
    var hint: String?
    var answer: String
    var detail: String?
    var note: String?
    var mastery = Mastery(day: 0)
    var dueOn: Date
    var reviewedOn: Date?

    var title: String { name ?? (question.isEmpty ? "New card" : question) }

    /// True until something is written on either side.
    var isBlank: Bool { [name, question, code, hint, answer, detail, note].allSatisfy { $0?.isEmpty ?? true } }

    /// Takes the text of an edited copy. A card always keeps a question, and loses any extra left blank.
    mutating func takeText(from draft: Card) {
        func tidy(_ text: String?) -> String? {
            let tidied = text?.trimmingCharacters(in: .whitespacesAndNewlines)
            return tidied?.isEmpty == false ? tidied : nil
        }
        question = tidy(draft.question) ?? question
        // The first line of code may be indented.
        code = tidy(draft.code) == nil ? nil : draft.code?.trimmingCharacters(in: .newlines)
        hint = tidy(draft.hint)
        answer = tidy(draft.answer) ?? ""
        detail = tidy(draft.detail)
        note = tidy(draft.note)
    }
}

nonisolated struct Deck: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
    var painting: Painting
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

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        painting = try container.decode(Painting.self, forKey: .painting)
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
