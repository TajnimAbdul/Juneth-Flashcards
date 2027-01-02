import Foundation

/// The cards in the settings, which are a deck like any other to look at.
nonisolated enum SettingsSection: Int, CaseIterable, Identifiable, Sendable {
    case general, study, backups, tutor, prompt

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .study: "Study"
        case .backups: "Backups"
        case .tutor: "AI"
        case .prompt: "System prompt"
        }
    }

    /// Whether there's something to write on it, as on a card that's being studied.
    var isEditable: Bool { self == .prompt }

    /// The one after it. After the last comes the first, as there's nothing to finish.
    var next: SettingsSection { Self(rawValue: rawValue + 1) ?? .general }

    /// Stands in for it wherever a deck's card is drawn.
    var card: Card {
        Card(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000005E\(rawValue + 1)")!, name: title, question: title, answer: "",
            dueOn: .distantFuture, reviewedOn: .distantPast
        )
    }
}

/// How the settings' own deck looks. It's in the library, so it's in the backups too.
nonisolated struct SettingsDeck: Codable, Hashable, Sendable {
    var style = CardStyle()
    var painting: Artwork?
    /// How much of the painting shows, from 0 to 1. The learner sets it to see what a mastery looks like.
    var reveal = 0.0

    var deck: Deck { Deck(id: Deck.settingsID, title: "Settings", painting: painting, style: style, cards: SettingsSection.allCases.map(\.card)) }
}

nonisolated extension Deck {
    /// Stands for the settings wherever a deck is asked for by its ID. It isn't one of the library's decks.
    static let settingsID = UUID(uuidString: "00000000-0000-0000-0000-0000000005E0")!
}
