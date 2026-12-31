import Foundation
import MCP

/// One conversation with the tutor. On the study screen, each card has its own.
nonisolated struct TutorChat: Codable, Identifiable, Hashable, Sendable {
    struct Message: Codable, Identifiable, Hashable, Sendable {
        enum Sender: String, Codable, Sendable { case you, tutor }

        var id = UUID()
        var sender: Sender
        var text: String
        var date: Date
        /// The part of an answer that the learner is asking about.
        var quote: String?
        var pictures: [Picture] = []
        /// What the tutor did in the app.
        var notes: [Note] = []
        /// What a Google search for it found.
        var sources: [Source] = []
        /// Google's own suggestions for searching further, as HTML. Its terms ask for them to be shown.
        var suggestions: String?
        /// The cards it would like to make, if they're many.
        var plan: [PlannedCards] = []
    }

    struct Source: Codable, Hashable, Sendable {
        var title: String
        var url: URL
    }

    struct PlannedCards: Codable, Hashable, Sendable {
        var topic: String
        var count: Int
    }

    /// A new card that asks the same as another.
    struct Duplicate: Codable, Identifiable, Hashable, Sendable {
        var card: Card.ID
        var other: Card.ID
        /// The answer it was made in, which it's shown under. `nil` in chats from before this was kept.
        var message: Message.ID?

        var id: Card.ID { card }
    }

    struct Note: Codable, Hashable, Sendable {
        var symbol: String
        var text: String
    }

    var id = UUID()
    /// `nil` for one from the home screen.
    var cardID: Card.ID?
    /// What the learner first wrote, or the card's title when they last wrote something. Show `Tutor.title(of:)` instead.
    var title: String
    var model: String
    /// How much the model thinks. `nil` until the learner chooses.
    var level: ThinkingLevel?
    var startedOn: Date
    var messages: [Message] = []
    /// In dollars, on the paid tier.
    var cost = 0.0

    /// Everything sent to Gemini and back, which it needs to carry on. It's let go of after the day of the chat, as the
    /// chat isn't carried on with then. Images are only named in it.
    var steps: [Value] = []
    /// What the steps already say about the card, so that only changes are added.
    var told: Told?
    /// Waiting for the learner to say which to keep.
    var duplicates: [Duplicate]?
    /// Whether the learner has seen a plan for many cards, and written something since.
    var isPlanSeen: Bool?

    struct Told: Codable, Hashable, Sendable {
        var hasSeenAnswer: Bool
        var revision: Int
        /// The card's title, if it had one.
        var name: String?
        /// Whether it says what the learner should know first.
        var hasPrerequisites: Bool?
    }

    var lastOn: Date { messages.last?.date ?? startedOn }
}

nonisolated extension TutorChat.Message {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        sender = try container.decode(Sender.self, forKey: .sender)
        text = try container.decode(String.self, forKey: .text)
        date = try container.decode(Date.self, forKey: .date)
        quote = try container.decodeIfPresent(String.self, forKey: .quote)
        pictures = try container.decodeIfPresent([Picture].self, forKey: .pictures) ?? []
        notes = try container.decodeIfPresent([TutorChat.Note].self, forKey: .notes) ?? []
        sources = try container.decodeIfPresent([TutorChat.Source].self, forKey: .sources) ?? []
        suggestions = try container.decodeIfPresent(String.self, forKey: .suggestions)
        plan = try container.decodeIfPresent([TutorChat.PlannedCards].self, forKey: .plan) ?? []
    }
}
