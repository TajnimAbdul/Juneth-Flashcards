import Foundation
import MCP

/// One conversation with the tutor.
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
        /// What the answer took. `nil` in those from before this was kept.
        var usage: AnswerUsage?
        /// What the tutor changed in the library for this answer, so that it can be undone.
        var changes: [LibraryChange] = []
        /// For what the learner said: how the chat was just before, so that it can go back there.
        var start: Start?
        /// For what the learner said: what earlier answers to it have changed that's still there.
        var left: [LibraryChange] = []
    }

    /// How a chat was before a message. It's let go of along with the steps.
    struct Start: Codable, Hashable, Sendable {
        /// How many steps there were.
        var steps: Int
        var told: Told?
        var attached: Attached?
        var brought: [Brought]?
        var isPlanSeen: Bool?
        /// What went along with the message: another chat, or a card that was thrown at this one.
        var carried: TutorChat.ID?
        var pointed: Card.ID?
        /// How it was once the message was ready to be answered. `nil` if it never got that far.
        var asked: Asked?
    }

    struct Asked: Codable, Hashable, Sendable {
        var told: Told?
        var attached: Attached?
        var isPlanSeen: Bool?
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
    /// What the learner has attached. Each card has a chat of its own.
    var context = ChatContext.none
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
    /// What the steps already say about a card, so that only changes are added.
    var told: Told?
    /// The same about what's attached. `nil` until something has been sent.
    var attached: Attached?
    /// What came along from other chats.
    var brought: [Brought]?
    /// Waiting for the learner to say which to keep.
    var duplicates: [Duplicate]?
    /// Whether the learner has seen a plan for many cards, and written something since.
    var isPlanSeen: Bool?

    /// A summary of another chat, which the steps have.
    struct Brought: Codable, Hashable, Sendable {
        var chat: TutorChat.ID
        /// How many messages there were in it.
        var messages: Int
        /// The last of them. `nil` in chats from before this was kept.
        var last: Message.ID?
        var text: String
    }

    struct Attached: Codable, Hashable, Sendable {
        var context: ChatContext
        /// What was listed, by ID.
        var list: [String: String] = [:]
        /// The cards whose answers it knows the learner has seen. `nil` if it hasn't been told that any are hidden.
        var seen: [Card.ID]?
    }

    struct Told: Codable, Hashable, Sendable {
        /// Which card it is. `nil` in chats from before there were contexts, where it's the chat's own.
        var card: Card.ID?
        var hasSeenAnswer: Bool
        var revision: Int
        /// The card's title, if it had one.
        var name: String?
        /// Whether it says what the learner should know first.
        var hasPrerequisites: Bool?
    }

    var lastOn: Date { messages.last?.date ?? startedOn }

    /// The card that's attached, if it's one.
    var cardID: Card.ID? { context.card }

    /// Whose chat it is: what was attached when the learner last sent something. What's been attached since doesn't count yet.
    var home: ChatContext { messages.isEmpty ? context : attached?.context ?? context }
}

nonisolated extension TutorChat {
    /// Chats from before there were contexts only say which card they're about, if any.
    private enum OldKeys: String, CodingKey { case cardID }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        model = try container.decode(String.self, forKey: .model)
        level = try container.decodeIfPresent(ThinkingLevel.self, forKey: .level)
        startedOn = try container.decode(Date.self, forKey: .startedOn)
        messages = try container.decode([Message].self, forKey: .messages)
        cost = try container.decode(Double.self, forKey: .cost)
        steps = try container.decode([Value].self, forKey: .steps)
        told = try container.decodeIfPresent(Told.self, forKey: .told)
        attached = try container.decodeIfPresent(Attached.self, forKey: .attached)
        brought = try container.decodeIfPresent([Brought].self, forKey: .brought)
        duplicates = try container.decodeIfPresent([Duplicate].self, forKey: .duplicates)
        isPlanSeen = try container.decodeIfPresent(Bool.self, forKey: .isPlanSeen)
        if let context = try container.decodeIfPresent(ChatContext.self, forKey: .context) {
            self.context = context
        } else {
            context = try decoder.container(keyedBy: OldKeys.self).decodeIfPresent(UUID.self, forKey: .cardID).map(ChatContext.card) ?? .none
            if !steps.isEmpty { attached = Attached(context: context) }
            told?.card = context.card
        }
    }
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
        usage = try container.decodeIfPresent(AnswerUsage.self, forKey: .usage)
        changes = try container.decodeIfPresent([LibraryChange].self, forKey: .changes) ?? []
        start = try container.decodeIfPresent(TutorChat.Start.self, forKey: .start)
        left = try container.decodeIfPresent([LibraryChange].self, forKey: .left) ?? []
    }
}
