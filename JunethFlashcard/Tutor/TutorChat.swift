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
    }

    struct Note: Codable, Hashable, Sendable {
        var symbol: String
        var text: String
    }

    var id = UUID()
    /// `nil` for one from the home screen.
    var cardID: Card.ID?
    /// The card's title, or what the learner first wrote.
    var title: String
    var model: String
    var startedOn: Date
    var messages: [Message] = []
    /// In dollars, on the paid tier.
    var cost = 0.0

    /// Everything sent to Gemini and back, which it needs to carry on. It's let go of after the day of the chat, as the
    /// chat isn't carried on with then. Images are only named in it.
    var steps: [Value] = []
    /// What the steps already say about the card, so that only changes are added.
    var told: Told?

    struct Told: Codable, Hashable, Sendable {
        var hasSeenAnswer: Bool
        var revision: Int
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
    }
}
