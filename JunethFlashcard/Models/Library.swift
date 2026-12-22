import Foundation

nonisolated enum Painting: String, Codable, CaseIterable, Sendable {
    case alpineDawn = "AlpineDawn"
    case botanicalCourtyard = "BotanicalCourtyard"
    case coastalCliffs = "CoastalCliffs"
    case autumnArchway = "AutumnArchway"

    /// The asset catalog name.
    var assetName: String { rawValue }
}

/// Per-card colour and font choices. A `nil` colour follows the app's light or dark default.
nonisolated struct CardStyle: Codable, Hashable, Sendable {
    var card: RGB?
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
    var style = CardStyle()
    var dueOn: Date
    var reviewedOn: Date?

    var title: String { name ?? question }
}

nonisolated struct Deck: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
    var painting: Painting
    var folderID: UUID?
    var cards: [Card]

    /// Average share of the painting revealed across the deck.
    var progress: Double {
        cards.isEmpty ? 0 : cards.map(\.mastery.progress).reduce(0, +) / Double(cards.count)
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
}

/// A question and answer that has been written but not yet added to a deck.
nonisolated struct CardDraft: Hashable, Sendable {
    var question: String
    var answer: String
}
