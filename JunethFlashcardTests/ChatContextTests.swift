import Foundation
import MCP
import SwiftUI
import Testing
@testable import JunethFlashcard

/// What's attached to a chat, and what the tutor is told about it.
@MainActor
struct ChatContextTests {
    private struct Library {
        let store = LibraryStore(fileURL: nil)
        let graphs: Deck.ID
        let maths: Deck.ID
        let bfs: Card.ID
        let tree: Card.ID
        let integral: Card.ID

        init() {
            (graphs, maths) = (store.createDeck("Graphs").id, store.createDeck("Maths").id)
            let cards = store.addCards([
                CardText(front: [Block(.title, "How long does BFS take?")], back: [Block(.title, "O(n + m)")]),
                CardText(front: [Block(.title, "What is a tree?")], back: [Block(.title, "Connected, no cycles")])
            ], toDeck: graphs)
            (bfs, tree) = (cards[0], cards[1])
            integral = store.addCards([CardText(front: [Block(.title, "What is an integral?")], back: [Block(.title, "An area")])], toDeck: maths)[0]
        }
    }

    private let library = Library()
    private var store: LibraryStore { library.store }

    /// What the app and the learner said in the last request, in the order it's sent.
    private func lastSaid(_ kit: TutorKit) -> [String] { kit.server.requests.last?.said ?? [] }

    // MARK: Saving

    @Test func aChatKeepsItsContext() throws {
        for context in [ChatContext.none, .card(library.bfs), .deck(library.graphs), .allDecks] {
            let chat = TutorChat(context: context, title: "Trees", model: "m", startedOn: .now, attached: .init(context: context, list: ["a": "b"], seen: [library.bfs]))
            #expect(try JSONDecoder().decode(TutorChat.self, from: JSONEncoder().encode(chat)) == chat)
        }
    }

    /// Those from before there were contexts are about their card, or nothing.
    @Test(arguments: [true, false]) func anOlderChatStillOpens(hasCard: Bool) async throws {
        let card = library.bfs, kit = try TutorKit(FakeGemini(.says("Hi."), .says("Still here.")), store: store)
        kit.tutor.follow(hasCard ? card : nil)
        await kit.ask("Hi")
        // As it was saved then.
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(kit.tutor.conversation.chat)) as? [String: Any])
        fields["context"] = nil
        fields["attached"] = nil
        if hasCard { fields["cardID"] = card.uuidString }
        if var told = fields["told"] as? [String: Any] { told["card"] = nil; fields["told"] = told }
        let old = try JSONDecoder().decode(TutorChat.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(old.context == (hasCard ? .card(card) : .none) && old.messages.count == 2 && old.attached?.context == old.context)
        store.chats.save(old)
        kit.reopen()
        kit.tutor.follow(hasCard ? card : nil)
        #expect(kit.tutor.conversation.id == old.id)
        // It isn't told again what it knows.
        await kit.ask("And now?")
        #expect(lastSaid(kit).filter { $0.contains("<app>") }.count == 1)
    }

    // MARK: What's on offer

    @Test func theMenuGoesByTheCardInFront() throws {
        let kit = try TutorKit(FakeGemini(), store: store), tutor = kit.tutor
        #expect(tutor.choices(for: library.bfs) == [.thisCard, .thisDeck, .allDecks, .none] && tutor.choices(for: nil) == [.allDecks, .none])
        tutor.follow(library.bfs)
        #expect(tutor.conversation.chat.context == .card(library.bfs) && tutor.choice(for: library.bfs) == .thisCard)
        // Another card's isn't "this" card.
        #expect(tutor.choice(for: library.tree) == nil)
        tutor.attach(tutor.context(.thisDeck, for: library.bfs))
        #expect(tutor.choice(for: library.tree) == .thisDeck && tutor.choice(for: library.integral) == nil)
        tutor.follow(nil)
        #expect(tutor.conversation.chat.context == .none && tutor.choice(for: nil) == ContextChoice.none)
    }

    @Test func theChipSaysWhatIsAttached() throws {
        let kit = try TutorKit(FakeGemini(), store: store), tutor = kit.tutor
        func name(_ context: ChatContext) -> String? { tutor.name(of: TutorChat(context: context, title: "", model: "", startedOn: .now)) }
        #expect(name(.card(library.bfs)) == "How long does BFS take?" && name(.deck(library.graphs)) == "Graphs (2 cards)" && name(.deck(library.maths)) == "Maths (1 card)")
        #expect(name(.allDecks) == "All decks" && name(.none) == nil)
        // A card that nothing was written on isn't counted, and what's deleted has no name any more.
        store.addBlankCard(toDeck: library.graphs)
        #expect(name(.deck(library.graphs)) == "Graphs (2 cards)")
        #expect(name(.deck(UUID())) == "Deleted deck" && name(.card(UUID())) == "Deleted card")
    }

    @Test func theMenuFindsContexts() {
        let all = ContextChoice.allCases
        #expect(ChatCommand.matching("", contexts: all).map(\.name).prefix(3) == ["Usage", "File", "Context"])
        #expect(ChatCommand.list(of: .context, [], [], all) == [.back(.context)] + all.map(ChatCommand.context))
        #expect(ChatCommand.matching("cont", contexts: all) == [.group(.context)] && ChatCommand.matching("this", contexts: all) == [.context(.thisCard), .context(.thisDeck)])
        #expect(ChatCommand.matching("all", contexts: all) == [.context(.allDecks)] && ChatCommand.matching("no c", contexts: all) == [.context(.none)])
        #expect(ChatCommand.matching("this", contexts: [.allDecks, .none]).isEmpty)
    }

    // MARK: When a new chat starts

    @Test func beforeAnythingIsSentOnlyTheChipChanges() throws {
        let kit = try TutorKit(FakeGemini(), store: store), tutor = kit.tutor
        tutor.follow(library.bfs)
        let id = tutor.conversation.id
        tutor.conversation.draft = "Hm"
        for context in [ChatContext.deck(library.graphs), .none, .allDecks, .deck(library.maths), .card(library.bfs)] {
            tutor.attach(context)
            #expect(tutor.conversation.id == id && tutor.conversation.chat.context == context && tutor.conversation.draft == "Hm")
        }
        #expect(store.chats.all.isEmpty)
    }

    /// With more attached, the chat goes on. What was sent before stays exactly as it was, or it would have to be paid for again.
    @Test func addingToItKeepsTheChat() async throws {
        let server = FakeGemini(.says("Hi."), .says("A card."), .says("A deck."), .says("All.")), kit = try TutorKit(server, store: store), tutor = kit.tutor
        tutor.follow(nil)
        await kit.ask("Hi")
        let id = tutor.conversation.id
        var sent: [Value] = [], expected: [(ChatContext, String)] = [
            (.card(library.bfs), "The learner has attached this card, from the deck \"Graphs\"."), (.deck(library.graphs), "The learner has attached their deck \"Graphs\"."),
            (.allDecks, "The learner has attached all their decks.")
        ]
        sent = tutor.conversation.chat.steps
        while !expected.isEmpty {
            let (context, words) = expected.removeFirst()
            tutor.attach(context)
            #expect(tutor.conversation.id == id)
            await kit.ask("And now?")
            let steps = tutor.conversation.chat.steps
            #expect(Array(steps.prefix(sent.count)) == sent && steps.count > sent.count)
            // Said once, along with the learner's message.
            let new = try #require(steps[sent.count].objectValue?["content"]?.arrayValue).compactMap { $0.objectValue?["text"]?.stringValue }
            #expect(new.count { $0.contains(words) } == 1 && new.last == "And now?", "\(new)")
            sent = steps
        }
        #expect(store.chats.all.count == 1 && store.chats.all.first?.context == .allDecks)
    }

    @Test func anythingElseStartsAnother() async throws {
        let changes: [(from: ChatContext, to: ChatContext)] = [
            (.card(library.bfs), .none), (.card(library.bfs), .deck(library.maths)), (.card(library.bfs), .card(library.tree)), (.deck(library.graphs), .card(library.bfs)),
            (.deck(library.graphs), .deck(library.maths)), (.deck(library.graphs), .none), (.allDecks, .deck(library.graphs)), (.allDecks, .none)
        ]
        for (from, to) in changes {
            let kit = try TutorKit(FakeGemini(.says("Hi.")), store: store), tutor = kit.tutor
            for chat in store.chats.all { store.chats.delete(chat.id) }
            tutor.follow(nil)
            tutor.attach(from)
            await kit.ask("Hi")
            let old = tutor.conversation
            (old.draft, old.draftQuote, old.draftPictures) = ("Half a question", "Hi.", [Picture(file: "a.png", width: 2, height: 1)])
            tutor.attach(to)
            let new = tutor.conversation
            #expect(new.id != old.id && new.chat.context == to && new.chat.messages.isEmpty && new.chat.steps.isEmpty, "\(from) \(to)")
            #expect(new.draft == "Half a question" && new.draftQuote == "Hi." && new.draftPictures.count == 1)
            // The old one stays as it was, without what moved over.
            #expect(old.draft.isEmpty && old.draftQuote == nil && old.draftPictures.isEmpty && store.chats[old.id]?.context == from)
            // With nothing attached, only what the learner writes counts.
            #expect(new.carried == (to == .none ? nil : old.id))
        }
    }

    // MARK: Going back

    /// Each context has its chat of the day, which comes back with it.
    @Test func aContextBringsItsChatBack() async throws {
        let kit = try TutorKit(FakeGemini(.says("Card."), .says("Nothing.")), store: store), tutor = kit.tutor
        tutor.follow(library.bfs)
        await kit.ask("Hi")
        let card = tutor.conversation.id
        tutor.attach(.none)
        await kit.ask("Hm")
        let none = tutor.conversation.id
        #expect(none != card)
        tutor.conversation.draft = "So"
        tutor.attach(.card(library.bfs))
        #expect(tutor.conversation.id == card && tutor.conversation.chat.messages.count == 2 && tutor.conversation.draft == "So")
        tutor.attach(.none)
        #expect(tutor.conversation.id == none && tutor.conversation.draft == "So")
        // Also from an empty one, and not on another day.
        tutor.startNew()
        tutor.attach(.card(library.bfs))
        #expect(tutor.conversation.id == card)
        tutor.attach(.deck(library.maths))
        kit.clock.now += 86_400
        tutor.attach(.card(library.bfs))
        #expect(tutor.conversation.id != card && tutor.conversation.chat.messages.isEmpty)
    }

    /// Once something has been sent with more attached, it's that context's chat. So there's none for the card any more.
    @Test func aChatGoesToWhatWasLastSentWith() async throws {
        let kit = try TutorKit(FakeGemini(.says("Card."), .says("Deck.")), store: store), tutor = kit.tutor
        tutor.follow(library.bfs)
        await kit.ask("Hi")
        let id = tutor.conversation.id
        // Nothing has been sent with the deck yet, so it's still the card's.
        tutor.attach(.deck(library.graphs))
        #expect(tutor.conversation.id == id && tutor.conversation.chat.context == .deck(library.graphs) && tutor.todaysChat(of: library.bfs)?.id == id)
        tutor.attach(.card(library.bfs))
        #expect(tutor.conversation.id == id && tutor.conversation.chat.context == .card(library.bfs) && tutor.conversation.carried == nil)
        // Nor if it's left and comes back.
        tutor.attach(.deck(library.graphs))
        tutor.follow(library.tree)
        tutor.follow(library.bfs)
        #expect(tutor.conversation.id == id && tutor.conversation.chat.context == .card(library.bfs))

        tutor.attach(.deck(library.graphs))
        await kit.ask("And the deck?")
        #expect(tutor.conversation.id == id && tutor.todaysChat(of: library.bfs) == nil && tutor.todaysChat(with: .deck(library.graphs))?.id == id)
        tutor.startNew()
        tutor.attach(.card(library.bfs))
        #expect(tutor.conversation.id != id && tutor.conversation.chat.messages.isEmpty)
        // The same as the card comes up again.
        tutor.follow(library.tree)
        tutor.follow(library.bfs)
        #expect(tutor.conversation.id != id && tutor.conversation.chat.messages.isEmpty)
    }

    /// What's been typed in both isn't lost.
    @Test func bothDraftsAreKept() async throws {
        let kit = try TutorKit(FakeGemini(.says("Card."), .says("Maths.")), store: store), tutor = kit.tutor
        tutor.follow(library.bfs)
        await kit.ask("Hi")
        tutor.conversation.draft = "Left here"
        tutor.follow(library.integral)
        await kit.ask("Hi")
        tutor.attach(.card(library.bfs))
        #expect(tutor.conversation.draft == "Left here")
        tutor.follow(library.integral)
        tutor.conversation.draft = "Brought along"
        tutor.attach(.card(library.bfs))
        #expect(tutor.conversation.draft == "Left here\nBrought along")
    }

    // MARK: Bringing the last chat along

    private static let summary = FakeGemini.Reply.says(#"{"summary":"They asked about BFS, and know what a queue is."}"#)

    /// Talks about the deck, then about a card, and goes back to the deck.
    private func backAtTheDeck(_ server: FakeGemini) async throws -> (kit: TutorKit, deck: TutorChat.ID, card: TutorChat.ID) {
        for reply in ["Deck.", "It uses a queue."] { server.add(.says(reply)) }
        let kit = try TutorKit(server, store: store), tutor = kit.tutor
        store.setPrerequisites([], of: library.bfs)
        tutor.follow(library.bfs)
        tutor.attach(.deck(library.graphs))
        await kit.ask("Quiz me")
        let deck = tutor.conversation.id
        tutor.attach(.card(library.bfs))
        tutor.conversation.leaveCarried()
        await kit.ask("How does BFS go?")
        let card = tutor.conversation.id
        tutor.attach(.deck(library.graphs))
        #expect(tutor.conversation.id == deck && card != deck && tutor.conversation.carried == card)
        return (kit, deck, card)
    }

    /// It's summed up once, with the next message, and stays there for the tutor to read again.
    @Test func theLastChatComesAlongOnce() async throws {
        let server = FakeGemini(), (kit, deck, card) = try await backAtTheDeck(server), tutor = kit.tutor
        let before = tutor.conversation.chat.steps, forms = server.formRequests.count
        server.addForm(Self.summary)
        server.add(.says("Right."))
        server.add(.says("Sure."))
        tutor.conversation.draft = "So what's next?"
        tutor.conversation.send(hasSeenAnswer: false)
        // The chip goes as it's sent.
        #expect(tutor.conversation.carried == nil)
        await kit.settle()
        let asked = try #require(server.formRequests.last?.said.first)
        #expect(server.formRequests.count == forms + 1 && asked.contains("Learner: How does BFS go?\n\nTutor: It uses a queue.") && asked.contains("hasn't seen the answer"))
        let steps = tutor.conversation.chat.steps
        #expect(Array(steps.prefix(before.count)) == before)
        let said = (steps[before.count].objectValue?["content"]?.arrayValue ?? []).compactMap { $0.objectValue?["text"]?.stringValue }
        #expect(said.count { $0.contains("called \"How long does BFS take?\"") && $0.contains("They asked about BFS, and know what a queue is.") } == 1 && said.last == "So what's next?")
        // Nothing of it is word for word.
        #expect(!said.joined().contains("It uses a queue."))

        await kit.ask("Go on")
        #expect(server.formRequests.count == forms + 1 && lastSaid(kit).count { $0.contains("comes here from another chat") } == 1)
        // Going there and back with nothing new said brings nothing.
        tutor.attach(.card(library.bfs))
        #expect(tutor.conversation.id == card && tutor.conversation.carried == deck)
        tutor.attach(.deck(library.graphs))
        #expect(tutor.conversation.id == deck && tutor.conversation.carried == nil)
    }

    @Test func itCanBeLeftOut() async throws {
        let server = FakeGemini(.says("Right.")), (kit, _, _) = try await backAtTheDeck(server), forms = server.formRequests.count
        kit.tutor.conversation.leaveCarried()
        await kit.ask("So?")
        #expect(server.formRequests.count == forms && !lastSaid(kit).contains { $0.contains("another chat") })
    }

    /// The answer comes anyway, and the chip is back for the next message.
    @Test func aSummaryThatFailsIsTriedAgain() async throws {
        let server = FakeGemini(), (kit, _, card) = try await backAtTheDeck(server), tutor = kit.tutor
        server.add(.says("Right."))
        await kit.ask("So?")
        #expect(kit.answers.last == "Right." && tutor.conversation.carried == card && !lastSaid(kit).contains { $0.contains("another chat") })
        server.addForm(Self.summary)
        server.add(.says("I see."))
        await kit.ask("And?")
        #expect(tutor.conversation.carried == nil && lastSaid(kit).contains { $0.contains("They asked about BFS") })
    }

    @Test func aNewChatBringsNothingByItself() async throws {
        let server = FakeGemini(), (kit, _, _) = try await backAtTheDeck(server)
        kit.tutor.startNew()
        #expect(kit.tutor.conversation.carried == nil)
        kit.tutor.follow(library.tree)
        #expect(kit.tutor.conversation.carried == nil)
    }

    // MARK: Titles

    @Test func aChatIsCalledAfterWhatItIsAbout() async throws {
        let kit = try TutorKit(FakeGemini(.says("Card."), .says("Deck."), .says("All.")), store: store), tutor = kit.tutor
        var title: String { tutor.title(of: tutor.conversation.chat) }
        tutor.follow(library.bfs)
        #expect(title == "New chat")
        await kit.ask("Hi")
        #expect(title == "How long does BFS take?")
        // Only once something has been sent.
        tutor.attach(.deck(library.graphs))
        #expect(title == "How long does BFS take?")
        await kit.ask("And the deck?")
        #expect(title == "Graphs")
        tutor.attach(.allDecks)
        #expect(title == "Graphs")
        await kit.ask("And the others?")
        #expect(title == "All decks")
        // What a deck was called is kept for when it's gone.
        tutor.startNew()
        #expect(title == "New chat")
        tutor.attach(.deck(library.maths))
        kit.server.add(.says("Hi."))
        await kit.ask("Hi")
        store.delete(library.maths)
        #expect(title == "Maths")
    }

    /// With nothing attached, the first message is summed up. Until then, and if that fails, it's what the message starts with.
    @Test func aChatAboutNothingIsCalledAfterTheFirstMessage() async throws {
        let server = FakeGemini(), kit = try TutorKit(server, store: store), tutor = kit.tutor
        let long = "I keep mixing up the two ways of going through a graph, can you tell me how I remember which is which?"
        func ask(_ text: String) async -> String {
            tutor.follow(nil)
            tutor.startNew()
            server.add(.says("Sure."))
            await kit.ask(text)
            for _ in 0..<20 { try? await Task.sleep(for: .milliseconds(20)) }
            return tutor.title(of: tutor.conversation.chat)
        }
        server.addForm(.says(#"{"title":"Telling BFS and DFS apart"}"#))
        #expect(await ask(long) == "Telling BFS and DFS apart")
        #expect(server.formRequests.last?.said.first?.contains(long) == true && store.chats.all.first?.title == "Telling BFS and DFS apart")
        // Only the first one counts.
        server.add(.says("Yes."))
        await kit.ask("And another question that's a good deal longer than forty letters?")
        #expect(tutor.title(of: tutor.conversation.chat) == "Telling BFS and DFS apart" && server.formRequests.count == 1)
        // One that's short needs no summary.
        #expect(await ask("What is a graph?") == "What is a graph?" && server.formRequests.count == 1)
        #expect(await ask(long).hasPrefix("I keep mixing up the two ways") && server.formRequests.count == 2)
    }

    // MARK: Going from card to card

    @Test func onlyACardsOwnChatGoesWithIt() async throws {
        let kit = try TutorKit(FakeGemini(.says("Hi."), .says("Deck."), .says("Nothing.")), store: store), tutor = kit.tutor
        tutor.follow(library.bfs)
        await kit.ask("Hi")
        let own = tutor.conversation.id
        #expect(!tutor.isStaying)
        tutor.move(to: library.tree)
        #expect(tutor.conversation.chat.context == .card(library.tree))
        tutor.move(to: library.bfs)
        #expect(tutor.conversation.id == own)

        for context in [ChatContext.deck(library.graphs), .none, .allDecks] {
            tutor.attach(context)
            let id = tutor.conversation.id
            #expect(tutor.isStaying)
            // Also to a card of another deck.
            for card in [library.tree, library.integral, library.bfs] { tutor.move(to: card) }
            #expect(tutor.conversation.id == id && tutor.conversation.chat.context == context)
        }
        // Opening it again on a card starts with that card.
        tutor.follow(library.tree)
        #expect(tutor.conversation.chat.context == .card(library.tree))
    }

    /// An earlier one is only there to be read.
    @Test func anEarlierChatDoesNotStay() async throws {
        let kit = try TutorKit(FakeGemini(.says("Hi.")), store: store), tutor = kit.tutor
        tutor.follow(library.bfs)
        tutor.attach(.deck(library.graphs))
        await kit.ask("Hi")
        kit.clock.now += 86_400 * 2
        #expect(!tutor.isStaying)
        tutor.move(to: library.tree)
        #expect(tutor.conversation.chat.context == .card(library.tree))
    }

    // MARK: Throwing a card

    @Test func aThrownCardIsAttached() async throws {
        let kit = try TutorKit(FakeGemini(.says("Hi."), .says("A hint.")), store: store), tutor = kit.tutor
        // To a chat without anything, where it goes on.
        tutor.follow(library.bfs)
        tutor.attach(.none)
        await kit.ask("Hi")
        let id = tutor.conversation.id
        tutor.take(library.bfs, asking: "Give me a hint")
        #expect(tutor.conversation.id == id && tutor.conversation.chat.context == .card(library.bfs) && tutor.conversation.draft == "Give me a hint")
        // To one with another deck, which it isn't in.
        tutor.attach(.deck(library.graphs))
        await kit.ask("And this?")
        tutor.take(library.integral, asking: "Give me a hint")
        #expect(tutor.conversation.id != id && tutor.conversation.chat.context == .card(library.integral) && tutor.conversation.draft == "Give me a hint")
    }

    /// The deck's chat stays, but "this card" has to mean something.
    @Test func aCardThrownAtItsDeckIsPointedOut() async throws {
        let kit = try TutorKit(FakeGemini(.says("Hi."), .says("Think of a queue."), .says("Yes.")), store: store), tutor = kit.tutor
        tutor.follow(library.tree)
        tutor.attach(.deck(library.graphs))
        await kit.ask("Hi")
        let id = tutor.conversation.id
        tutor.take(library.bfs, asking: "Give me a hint")
        #expect(tutor.conversation.id == id && tutor.conversation.chat.context == .deck(library.graphs) && tutor.conversation.draft == "Give me a hint")
        tutor.conversation.send(hasSeenAnswer: false)
        await kit.settle()
        let said = lastSaid(kit), pointed = try #require(said.first { $0.contains("By \"this card\"") })
        #expect(pointed.contains(library.bfs.uuidString) && pointed.contains("hasn't seen the answer yet. Don't give it away.") && said.last == "Give me a hint")
        // Once, and its answer is news when it's been seen.
        await kit.ask("Go on", hasSeenAnswer: true)
        #expect(lastSaid(kit).count { $0.contains("By \"this card\"") } == 1 && lastSaid(kit).contains { $0.contains("The learner has seen the answer.") })
    }

    @Test func aThrownCardIsForgottenAlongWithItsDeck() async throws {
        let kit = try TutorKit(FakeGemini(.says("Hi."), .says("Hm.")), store: store), tutor = kit.tutor
        tutor.follow(library.tree)
        tutor.attach(.deck(library.graphs))
        await kit.ask("Hi")
        tutor.take(library.bfs, asking: "Give me a hint")
        tutor.attach(.none)
        #expect(tutor.conversation.draft == "Give me a hint" && tutor.conversation.pointed == nil)
        await kit.ask("Hm")
        #expect(!lastSaid(kit).contains { $0.contains(library.bfs.uuidString) })
    }

    // MARK: What it's told

    @Test func aDeckIsATableOfContents() async throws {
        let kit = try TutorKit(FakeGemini(.says("Hi.")), store: store), tutor = kit.tutor
        store.setNames([library.tree: "Trees"])
        tutor.follow(library.bfs)
        tutor.attach(.deck(library.graphs))
        await kit.ask("Hi")
        let told = try #require(lastSaid(kit).first)
        #expect(told.contains("their deck \"Graphs\". Its ID is \(library.graphs.uuidString), and it has 2 cards."))
        #expect(told.contains("- \(library.bfs.uuidString): How long does BFS take?\n- \(library.tree.uuidString): Trees"))
        // Never what's on them.
        #expect(!told.contains("O(n + m)") && !told.contains("no cycles") && !told.contains("What is a tree?") && !told.contains("integral"))
        #expect(told.contains("haven't seen the answer of any of these cards yet"))
    }

    @Test func aLongDeckIsCutOff() async throws {
        let deck = store.createDeck("Long").id
        let cards = store.addCards((0..<350).map { CardText(front: [Block(.title, "Question \($0)?")], back: [Block(.title, "Answer")]) }, toDeck: deck)
        let kit = try TutorKit(FakeGemini(.says("Hi."), .says("Yes.")), store: store)
        kit.tutor.follow(cards[0])
        kit.tutor.attach(.deck(deck))
        await kit.ask("Hi")
        let told = try #require(lastSaid(kit).first)
        #expect(told.contains("350 cards") && told.contains("Question 299?") && !told.contains("Question 300?") && told.contains("There are 50 more."))
        await kit.ask("And?")
        #expect(lastSaid(kit).count { $0.contains("<app>") } == 1)
    }

    @Test func allDecksAreOnlyNamesAndSizes() async throws {
        let kit = try TutorKit(FakeGemini(.says("Hi."), .says("Hm.")), store: store), tutor = kit.tutor
        tutor.follow(nil)
        tutor.attach(.allDecks)
        // On the home screen, nobody is being tested.
        tutor.conversation.draft = "Hi"
        tutor.conversation.send(hasSeenAnswer: nil)
        await kit.settle()
        let told = try #require(lastSaid(kit).first)
        #expect(told.contains("- \(library.graphs.uuidString): Graphs (2 cards)\n- \(library.maths.uuidString): Maths (1 card)"))
        #expect(!told.contains("BFS") && !told.contains("hidden"))
        // Then the chat is opened again while studying.
        await kit.ask("Quiz me")
        #expect(lastSaid(kit).contains { $0.contains("Every one of them is hidden.") })
    }

    @Test func withoutContextItKnowsNothing() async throws {
        let kit = try TutorKit(FakeGemini(.says("Hi.")), store: store), tutor = kit.tutor
        tutor.follow(library.bfs)
        tutor.attach(.none)
        await kit.ask("Hi")
        let said = lastSaid(kit)
        #expect(said.count == 2 && said.last == "Hi" && !said[0].contains("BFS") && !said[0].contains("Graphs") && !said[0].contains(library.bfs.uuidString))
        // Nor are its prerequisites worked out.
        #expect(kit.server.formRequests.isEmpty)
    }

    /// Only what has changed is said again: what was seen, and what's in the deck. What the tutor did itself isn't.
    @Test func itHearsWhatHasChanged() async throws {
        let server = FakeGemini(.says("Hi."), .says("Yes.")), kit = try TutorKit(server, store: store), tutor = kit.tutor
        tutor.follow(library.bfs)
        tutor.attach(.deck(library.graphs))
        await kit.ask("Hi")
        func news(_ text: String, seen: Set<Card.ID>) async -> String? {
            let before = tutor.conversation.chat.steps.count
            tutor.conversation.draft = text
            tutor.conversation.send { seen.contains($0) }
            await kit.settle()
            let texts = (tutor.conversation.chat.steps[before].objectValue?["content"]?.arrayValue ?? []).compactMap { $0.objectValue?["text"]?.stringValue }
            return texts.first { $0.hasPrefix("<app>") }
        }
        #expect(await news("And?", seen: []) == nil)
        server.add(.says("Now you've seen it."))
        let seen = try #require(await news("I've seen it", seen: [library.tree]))
        #expect(seen.contains("has now seen the answers of \"What is a tree?\"") && !seen.contains("BFS"))
        // The learner adds one, and deletes another.
        let added = store.addCards([CardText(front: [Block(.title, "What is a cycle?")], back: [Block(.title, "A loop")])], toDeck: library.graphs)[0]
        store.deleteCard(library.bfs)
        server.add(.says("Right."))
        let changed = try #require(await news("And now?", seen: [library.tree]))
        #expect(changed.contains("new, or have changed, in what's attached:\n- \(added.uuidString): What is a cycle?") && changed.contains("no longer in it:\n- \(library.bfs.uuidString)") && !changed.contains("seen"))
        // The tutor adds one.
        let card: Value = ["front": [["kind": "title", "text": "What is a leaf?"]], "back": [["kind": "title", "text": "A node without children"]]]
        server.add(.calls(("add_cards", MemoryTools.json(["deck_id": .string(library.graphs.uuidString), "cards": [card]]))))
        server.add(.says("Added."))
        server.add(.says("You're welcome."))
        await kit.ask("Add one about leaves")
        #expect(store.deck(library.graphs)?.cards.count == 3)
        #expect(await news("Thanks", seen: [library.tree]) == nil)
    }

    @Test func anAttachedDeckCanBeDeleted() async throws {
        let kit = try TutorKit(FakeGemini(.says("Hi."), .says("Oh.")), store: store), tutor = kit.tutor
        tutor.follow(library.bfs)
        tutor.attach(.deck(library.graphs))
        await kit.ask("Hi")
        store.delete(library.graphs)
        await kit.ask("And now?")
        #expect(lastSaid(kit).contains { $0.contains("Everything that was attached has been deleted.") } && tutor.conversation.state == .idle)
    }

    // MARK: What it may do

    /// The context says where it begins, and not what it can reach.
    @Test(arguments: [ContextChoice.thisDeck, .none]) func itsToolsReachEverything(choice: ContextChoice) async throws {
        let integral = try #require(store.card(library.integral))
        let edit: Value = ["card_id": .string(library.integral.uuidString), "revision": .int(integral.revision), "back": [["kind": "title", "text": "The area under a curve"]]]
        let new: Value = ["front": [["kind": "title", "text": "What is a derivative?"]], "back": [["kind": "title", "text": "A slope"]]]
        let server = FakeGemini(.calls(("edit_card", MemoryTools.json(edit)), ("add_cards", MemoryTools.json(["deck_id": .string(library.maths.uuidString), "cards": [new]]))), .says("Done."))
        let kit = try TutorKit(server, store: store)
        kit.tutor.follow(library.bfs)
        kit.tutor.attach(kit.tutor.context(choice, for: library.bfs))
        await kit.ask("Edit the card on integrals, and add one on derivatives")
        #expect(store.card(library.integral)?.back.first?.text.string == "The area under a curve" && store.deck(library.maths)?.cards.count == 2)
        let request = try #require(server.requests.last?.body.objectValue)
        #expect((request["tools"]?.arrayValue?.count ?? 0) >= TutorTools.all.count)
    }

    /// The instructions are the same in every chat, as they come first and are what's read again most.
    @Test func theInstructionsDoNotDependOnIt() async throws {
        let kit = try TutorKit(FakeGemini(), store: store), tutor = kit.tutor
        for context in [ChatContext.none, .card(library.bfs), .deck(library.graphs), .allDecks] {
            tutor.attach(context)
            tutor.startNew()
            kit.server.add(.says("Hi."))
            await kit.ask("Hi")
        }
        #expect(Set(kit.server.requests.map { $0.body.objectValue?["system_instruction"]?.stringValue ?? "" }).count == 1)
    }
}
