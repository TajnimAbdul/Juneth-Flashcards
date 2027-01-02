import Foundation
import MCP

/// What the learner has attached to a chat, which is what the tutor knows from the start. It doesn't limit what the tutor may do:
/// its tools reach everything in every chat.
nonisolated enum ChatContext: Codable, Hashable, Sendable {
    /// Only what the learner writes.
    case none
    case card(Card.ID)
    case deck(Deck.ID)
    case allDecks

    var card: Card.ID? { if case .card(let id) = self { id } else { nil } }

    var symbol: String {
        switch self {
        case .none: ContextChoice.none.symbol
        case .card: ContextChoice.thisCard.symbol
        case .deck: ContextChoice.thisDeck.symbol
        case .allDecks: ContextChoice.allDecks.symbol
        }
    }
}

/// What the `/` menu offers as a context, which goes by the card in front of the learner.
nonisolated enum ContextChoice: CaseIterable, Hashable, Sendable {
    case thisCard, thisDeck, allDecks, none

    var name: String {
        switch self {
        case .thisCard: "This card"
        case .thisDeck: "This deck"
        case .allDecks: "All decks"
        case .none: "No context"
        }
    }

    var symbol: String {
        switch self {
        case .thisCard: "rectangle.portrait"
        case .thisDeck: "rectangle.stack"
        case .allDecks: "square.stack.3d.up"
        case .none: "circle.slash"
        }
    }

    /// Other words people try.
    var aliases: [String] {
        switch self {
        case .thisCard: ["card"]
        case .thisDeck: ["deck"]
        case .allDecks: ["decks", "library", "everything"]
        case .none: ["nothing", "none", "remove"]
        }
    }
}

extension Deck {
    /// Cards that nothing has been written on don't count, as in the tutor's tools.
    nonisolated var writtenCards: [Card] { cards.filter { !$0.isBlank } }
}

// MARK: - What's attached, as the tutor is told

/// A context with what's in it now.
nonisolated enum Attachment {
    case none
    /// - prerequisites: What `MemoryTools` says about them. `nil` if they haven't been worked out.
    case card(Card, Deck, prerequisites: Value?, hasSeenAnswer: Bool)
    case deck(Deck, seen: [Card]?)
    case allDecks([Deck], seen: [Card]?)

    /// More than this would cost too much, as the whole chat is sent with every message.
    static let mostListed = 300

    /// What's listed, each with its ID.
    var list: [(id: UUID, text: String)] {
        switch self {
        case .none, .card: []
        case .deck(let deck, _): deck.writtenCards.map { ($0.id, $0.plainTitle) }
        case .allDecks(let decks, _): decks.map { ($0.id, "\($0.title) (\(counted($0.writtenCards.count, "card")))") }
        }
    }

    /// The cards in it whose answers the learner has seen while studying. `nil` while they aren't studying, when nothing is hidden.
    var seen: [Card]? {
        switch self {
        case .none, .card: nil
        case .deck(_, let seen), .allDecks(_, let seen): seen
        }
    }
}

extension Tutor {
    // MARK: What can be attached

    /// - Parameter card: The one in front of the learner, or `nil` on the home screen.
    func choices(for card: Card.ID?) -> [ContextChoice] {
        card.flatMap(store.deck(containing:)) == nil ? [.allDecks, .none] : ContextChoice.allCases
    }

    func context(_ choice: ContextChoice, for card: Card.ID?) -> ChatContext {
        switch choice {
        case .thisCard: card.map(ChatContext.card) ?? .none
        case .thisDeck: card.flatMap(store.deck(containing:)).map { .deck($0.id) } ?? .none
        case .allDecks: .allDecks
        case .none: .none
        }
    }

    /// The choice that the open chat has, if it's one of those on offer.
    func choice(for card: Card.ID?) -> ContextChoice? { choices(for: card).first { context($0, for: card) == conversation.chat.context } }

    /// What to call it. `nil` if nothing is attached.
    func name(of chat: TutorChat) -> String? {
        switch chat.context {
        case .none: nil
        case .card(let id): store.card(id)?.plainTitle ?? "Deleted card"
        case .deck(let id): store.deck(id).map { "\($0.title) (\(counted($0.writtenCards.count, "card")))" } ?? "Deleted deck"
        case .allDecks: "All decks"
        }
    }

    /// Whether a card is part of a context.
    func has(_ card: Card.ID, _ context: ChatContext) -> Bool {
        switch context {
        case .none: false
        case .card(let id): id == card
        case .deck(let id): store.deck(containing: card)?.id == id
        case .allDecks: true
        }
    }

    /// Whether everything in one context is in the other as well.
    private func isMore(_ new: ChatContext, than old: ChatContext) -> Bool {
        switch (old, new) {
        case (_, .none): false
        case (.none, _): true
        case (.card(let card), .deck), (.card(let card), .allDecks): has(card, new)
        case (.deck, .allDecks): true
        default: false
        }
    }

    /// Changes what's attached. If there's a chat with it from today, that one is back. Otherwise the chat carries on if there's only more
    /// attached to it, and there's a new one for anything else, as the tutor can't be made to forget. What the learner has typed goes along.
    func attach(_ context: ChatContext) {
        let old = conversation
        guard context != old.chat.context else { return }
        // Nothing has been sent since something else was attached, so it's still the chat it was.
        if !old.chat.messages.isEmpty, old.chat.home == context { return old.attach(context) }
        if let earlier = todaysChat(with: context), earlier.id != old.id {
            show(earlier)
        } else if old.chat.messages.isEmpty || isMore(context, than: old.chat.home) {
            return old.attach(context)
        } else {
            show(fresh(context))
        }
        conversation.takeOver(from: old)
    }

    /// What a chat is called: whatever it's about, or what the learner first wrote.
    func title(of chat: TutorChat) -> String {
        guard !chat.messages.isEmpty else { return "New chat" }
        return switch chat.home {
        case .card(let id): store.card(id)?.title ?? chat.title
        case .deck(let id): store.deck(id)?.title ?? chat.title
        case .allDecks: "All decks"
        case .none: chat.title
        }
    }

    /// Whether a chat has anything to bring along to another that isn't there yet.
    func canBring(_ id: TutorChat.ID, to chat: TutorChat) -> Bool {
        guard id != chat.id, let messages = store.chats[id]?.messages, let last = messages.last else { return false }
        guard let brought = chat.brought?.last(where: { $0.chat == id }) else { return true }
        // There can be fewer than before, if the learner went back in it.
        return brought.last.map { $0 != last.id } ?? (messages.count > brought.messages)
    }

    /// Takes a card that was thrown at the chat, and puts its question in the box.
    func take(_ card: Card.ID, asking question: String) {
        if conversation.chat.context.card != nil || !canCarryOn(conversation.chat) {
            // An earlier chat may be open, or another card's.
            follow(card)
        } else if has(card, conversation.chat.context) {
            // "This card" wouldn't say which one.
            conversation.point(at: card)
        } else {
            attach(.card(card))
        }
        conversation.suggest(question)
    }

    /// What's in a context now.
    /// - Parameter hasSeenAnswer: `nil` while the learner isn't studying.
    func attachment(_ context: ChatContext, hasSeenAnswer: ((Card.ID) -> Bool)?) -> Attachment {
        switch context {
        case .none: return .none
        case .card(let id):
            guard let card = store.card(id), let deck = store.deck(containing: id) else { return .none }
            return .card(card, deck, prerequisites: MemoryTools.prerequisites(of: card, in: store), hasSeenAnswer: hasSeenAnswer?(id) ?? false)
        case .deck(let id):
            guard let deck = store.deck(id) else { return .none }
            return .deck(deck, seen: hasSeenAnswer.map { hasSeen in deck.writtenCards.filter { hasSeen($0.id) } })
        case .allDecks:
            return .allDecks(store.decks, seen: hasSeenAnswer.map { hasSeen in store.decks.flatMap(\.writtenCards).filter { hasSeen($0.id) } })
        }
    }
}
