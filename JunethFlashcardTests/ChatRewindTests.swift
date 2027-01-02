import Foundation
import MCP
import Testing
@testable import JunethFlashcard

/// Going back in a chat: another answer to the last message.
@MainActor
struct ChatRewindTests {
    private let store = LibraryStore(fileURL: nil)
    private let deck: Deck
    private let card: Card

    init() throws {
        deck = store.createDeck("Graphs")
        card = try #require(store.card(store.addCards([
            CardText(front: [Block(.title, "What is a tree?")], back: [Block(.title, "Connected, no cycles")]),
            CardText(front: [Block(.title, "What is a leaf?")], back: [Block(.title, "Degree 1")])
        ], toDeck: deck.id)[0]))
        store.setPrerequisites([], of: card.id)
    }

    private func kit(_ replies: FakeGemini.Reply...) throws -> TutorKit {
        let server = FakeGemini()
        replies.forEach(server.add)
        let kit = try TutorKit(server, store: store)
        kit.tutor.follow(card.id)
        return kit
    }

    private func json(_ value: Value) -> String { MemoryTools.json(value) }
    private func title(_ text: String) -> Value { [["kind": "title", "text": .string(text)]] }
    private func add(_ questions: String...) -> (String, String) {
        ("add_cards", json(["deck_id": .string(deck.id.uuidString), "cards": .array(questions.map { ["front": title($0), "back": title("A")] })]))
    }
    private var questions: [String] { store.deck(deck.id)?.cards.map(\.question) ?? [] }

    // MARK: Another answer

    @Test func anotherAnswerTakesThePlaceOfTheLast() async throws {
        let kit = try kit(.says("First."), .says("Second."), .says("Third."), .says("Fourth."))
        await kit.ask("Why?")
        await kit.ask("And then?")
        let asked = kit.server.requests[1].body.objectValue?["input"]
        #expect(asked != nil)
        kit.tutor.conversation.regenerate(hasSeenAnswer: nil)
        #expect(kit.answers == ["First."] && !kit.tutor.conversation.canRegenerate)
        await kit.settle()
        #expect(kit.answers == ["First.", "Third."])
        // It's asked exactly the same, so it doesn't know that there was another answer.
        #expect(kit.server.requests[2].body.objectValue?["input"] == asked)
        // And it goes on from the new one.
        await kit.ask("Oh")
        let last = json(kit.server.requests[3].body)
        #expect(last.contains("Third.") && !last.contains("Second."))
    }

    @Test func onlyAFinishedAnswerCanBeWrittenAgain() async throws {
        let kit = try kit(.says("First."), .failing(500, "Busy"), .says("Later."))
        let conversation = kit.tutor.conversation
        #expect(!conversation.canRegenerate)
        await kit.ask("Why?")
        #expect(conversation.canRegenerate)
        await kit.ask("And?")
        // That has a button of its own.
        #expect(!conversation.canRegenerate)
        conversation.regenerate(hasSeenAnswer: nil)
        #expect(kit.server.requests.count == 2)
        conversation.tryAgain()
        await kit.settle()
        #expect(kit.answers == ["First.", "Later."] && conversation.canRegenerate)
        // Nor one from an earlier day, also once the app has been opened again.
        kit.clock.now += 2 * 86_400
        #expect(!conversation.canRegenerate)
        kit.reopen()
        let chat = try #require(store.chats.all.first)
        #expect(chat.messages.count == 4 && chat.messages.allSatisfy { $0.start == nil } && chat.steps.isEmpty)
    }

    @Test func whatTheLastAnswerMadeStaysAndIsntMadeTwice() async throws {
        let kit = try kit(.calls(add("What is a forest?", "What is a root?")), .says("Made them."), .says("There."), .says("Again."))
        await kit.ask("Make cards")
        #expect(questions.count == 4)
        kit.tutor.conversation.regenerate(hasSeenAnswer: nil)
        await kit.settle()
        #expect(kit.answers == ["There."] && questions.count == 4)
        let request = json(kit.server.requests[2].body), made = try #require(store.deck(deck.id)?.cards.last)
        #expect(request.contains("don't do it again") && request.contains(made.id.uuidString) && request.contains("What is a root?"))
        // It only hears what's there, and not what it said or how it did it.
        #expect(!request.contains("Made them.") && !request.contains("add_cards gave") && !request.contains("function_result"))

        // A third one still hears of it, once.
        kit.tutor.conversation.regenerate(hasSeenAnswer: nil)
        await kit.settle()
        #expect(json(kit.server.requests[3].body).components(separatedBy: "don't do it again").count == 2)
    }

    @Test func itHearsWhatTheCardSaysNow() async throws {
        let edit = ("edit_card", json(["card_id": .string(card.id.uuidString), "revision": .int(card.revision), "back": title("A connected graph with n − 1 edges")]))
        let kit = try kit(.calls(edit), .says("Done."), .says("It's better now."))
        await kit.ask("Improve it")
        kit.tutor.conversation.regenerate(hasSeenAnswer: { _ in true })
        await kit.settle()
        let request = json(kit.server.requests[2].body), revision = try #require(store.card(card.id)?.revision)
        #expect(request.contains("It now says") && request.contains("n − 1 edges") && request.contains("at revision \(revision)"))
        #expect(request.contains("You changed the card") && request.contains("The learner has seen the answer"))
        #expect(kit.tutor.conversation.chat.told?.revision == revision)
    }

    // MARK: Changing a message

    private func edit(_ kit: TutorKit, _ index: Int, to text: String) async {
        let conversation = kit.tutor.conversation
        conversation.edit(conversation.chat.messages[index].id)
        conversation.draft = text
        conversation.send(hasSeenAnswer: false)
        await kit.settle()
    }

    @Test func aChangedMessageTakesAwayWhatCameAfterIt() async throws {
        let kit = try kit(.says("First."), .says("Second."), .says("Third."), .says("New."), .says("More."))
        for text in ["One", "Two", "Three"] { await kit.ask(text) }
        await edit(kit, 2, to: "Two, changed")
        #expect(kit.tutor.conversation.chat.messages.map(\.text) == ["One", "First.", "Two, changed", "New."])
        // It gets exactly what it got for the second message, but for that message.
        let before = kit.server.requests[1].steps, after = kit.server.requests[3].steps
        #expect(after.count == before.count && Array(after.dropLast()) == Array(before.dropLast()))
        let all = json(kit.server.requests[3].body)
        #expect(all.contains("First.") && all.contains("Two, changed") && !all.contains("Second.") && !all.contains("Three") && !all.contains("don't do it again"))
        await kit.ask("And?")
        #expect(json(kit.server.requests[4].body).contains("New.") && kit.answers == ["First.", "New.", "More."])
        #expect(store.chats[kit.tutor.conversation.id]?.messages.count == 6)
    }

    @Test func theFirstMessageStartsTheChatAgain() async throws {
        let kit = try kit(.says("First."), .says("New."))
        await kit.ask("One")
        store.setNames([card.id: "Trees"])
        await edit(kit, 0, to: "Uno")
        let request = kit.server.requests[1]
        // The card is told about again, as it is now.
        #expect(request.steps.count == 1 && request.said.first?.contains("is studying this card") == true && request.said.first?.contains("Trees") == true)
        #expect(kit.tutor.conversation.chat.messages.map(\.text) == ["Uno", "New."])
    }

    @Test func itCanBeLeftAsItWas() async throws {
        let kit = try kit(.says("First."), .says("Second.")), conversation = kit.tutor.conversation
        let picture = try #require(store.pictures.add(TestImage.data(40, 20)))
        (conversation.draftQuote, conversation.draftPictures) = ("A quote", [picture])
        await kit.ask("One")
        conversation.draft = "Half written"
        let first = conversation.chat.messages[0]
        conversation.edit(first.id)
        #expect(conversation.draft == "One" && conversation.draftQuote == "A quote" && conversation.draftPictures == [picture] && conversation.editing == first.id)
        conversation.cancelEditing()
        #expect(conversation.draft == "Half written" && conversation.draftQuote == nil && conversation.draftPictures.isEmpty && conversation.editing == nil)
        #expect(conversation.chat.messages.count == 2 && kit.server.requests.count == 1)
        // Once it's sent, what was being written is back.
        await edit(kit, 0, to: "Changed")
        #expect(conversation.draft == "Half written" && conversation.chat.messages[0].pictures == [picture])
        // An answer can't be changed.
        conversation.edit(conversation.chat.messages[1].id)
        #expect(conversation.editing == nil)
    }

    @Test func itStopsTheAnswerThatsBeingWritten() async throws {
        let kit = try kit(.says("One ", "two ", "three ", "four", pause: .milliseconds(80)), .says("Better.")), conversation = kit.tutor.conversation
        conversation.draft = "Cuont"
        conversation.send(hasSeenAnswer: false)
        for _ in 0..<200 where conversation.reply.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        conversation.edit(conversation.chat.messages[0].id)
        #expect(conversation.isAnswering && conversation.canSend)
        conversation.draft = "Count"
        conversation.send(hasSeenAnswer: false)
        await kit.settle()
        #expect(conversation.chat.messages.map(\.text) == ["Count", "Better."])
        #expect(!json(kit.server.requests[1].body).contains("stopped your answer"))
    }

    @Test func itWorksAfterSomethingWentWrong() async throws {
        let kit = try kit(.failing(500, "Busy"), .says("Better.")), conversation = kit.tutor.conversation
        await kit.ask("One")
        #expect(conversation.canEdit(conversation.chat.messages[0]))
        await edit(kit, 0, to: "Two")
        #expect(conversation.chat.messages.map(\.text) == ["Two", "Better."] && conversation.state == .idle)
    }

    @Test func aMessageFromAnEarlierDayCantBeChanged() async throws {
        let kit = try kit(.says("First."))
        await kit.ask("One")
        kit.clock.now += 2 * 86_400
        let conversation = kit.tutor.conversation
        #expect(!conversation.canEdit(conversation.chat.messages[0]))
        conversation.edit(conversation.chat.messages[0].id)
        #expect(conversation.editing == nil)
    }

    /// The chat that came along with a message does so again once it's changed.
    @Test func whatWentAlongGoesAlongAgain() async throws {
        let kit = try kit(.says("A tree has n − 1 edges."), .says("Three."), .says("Three, again."))
        kit.server.addForm(.says(#"{"summary":"They asked about edges."}"#))
        kit.server.addForm(.says(#"{"summary":"They asked about edges."}"#))
        await kit.ask("How many edges?")
        let first = kit.tutor.conversation.id, leaf = try #require(store.deck(deck.id)?.cards.last)
        store.setPrerequisites([], of: leaf.id)
        kit.tutor.attach(.card(leaf.id))
        #expect(kit.tutor.conversation.id != first && kit.tutor.conversation.carried == first)
        await kit.ask("How many cards?")
        #expect(kit.tutor.conversation.chat.brought?.count == 1)
        await edit(kit, 0, to: "How many cards are there?")
        #expect(kit.tutor.conversation.chat.brought?.count == 1 && kit.server.formRequests.count == 2)
    }

    // MARK: Undoing what the tutor did

    @Test func theLearnerDecidesWhetherToUndo() async throws {
        for undoing in [true, false] {
            let store = LibraryStore(fileURL: nil), deck = store.createDeck("Graphs"), id = store.addCards([CardText(front: [Block(.title, "What is a tree?")], back: [Block(.title, "A")])], toDeck: deck.id)[0]
            store.setPrerequisites([], of: id)
            let add = ("add_cards", json(["deck_id": .string(deck.id.uuidString), "cards": [["front": title("New one"), "back": title("A")]]]))
            let edit = ("edit_card", json(["card_id": .string(id.uuidString), "revision": 1, "front": title("What's a tree?")]))
            let kit = try TutorKit(FakeGemini(.says("Hi."), .calls(add, edit), .says("Done."), .says("Sure."), .says("New."), .says("Newer.")), store: store)
            kit.tutor.follow(id)
            for text in ["Hi", "Improve my deck", "Thanks"] { await kit.ask(text) }
            let conversation = kit.tutor.conversation
            func questions() -> [String] { store.deck(deck.id)?.cards.map(\.question) ?? [] }
            #expect(questions() == ["What's a tree?", "New one"])

            // Nothing was done after the last message, so there's nothing to ask.
            conversation.edit(conversation.chat.messages[4].id)
            conversation.draft = "Thank you"
            conversation.send(hasSeenAnswer: false)
            #expect(conversation.undoQuestion == nil)
            await kit.settle()

            conversation.edit(conversation.chat.messages[2].id)
            conversation.draft = "Only explain it"
            conversation.send(hasSeenAnswer: false)
            #expect(conversation.undoQuestion?.done.map(\.text) == ["Made 1 card", "Edited 1 card"])
            #expect(conversation.chat.messages.count == 6 && kit.server.requests.count == 5 && conversation.editing != nil)
            conversation.cancelUndoQuestion()
            #expect(conversation.undoQuestion == nil && conversation.draft == "Only explain it")

            conversation.send(undoing: undoing) { _ in false }
            await kit.settle()
            #expect(conversation.undoQuestion == nil && conversation.chat.messages.map(\.text) == ["Hi", "Hi.", "Only explain it", "Newer."])
            let request = json(kit.server.requests[5].body), sent = conversation.chat.messages[2]
            #expect(!request.contains("Improve my deck"))
            if undoing {
                #expect(questions() == ["What is a tree?"] && store.binnedItems.first?.title == "New one")
                #expect(!request.contains("don't do it again") && !request.contains("New one") && sent.left.isEmpty)
                #expect(sent.notes.map(\.text) == ["Undone: made 1 card, edited 1 card"])
            } else {
                #expect(questions() == ["What's a tree?", "New one"])
                #expect(request.contains("don't do it again") && request.contains("New one") && request.contains("It now says") && sent.notes.isEmpty)
                // It can still be undone when it's changed once more.
                conversation.edit(sent.id)
                conversation.send(hasSeenAnswer: false)
                #expect(conversation.undoQuestion?.done.count == 2)
            }
        }
    }

    @Test func itSaysWhatItCouldntUndo() async throws {
        let kit = try kit(.calls(add("One", "Two")), .says("Made."), .says("New.")), conversation = kit.tutor.conversation
        await kit.ask("Make cards")
        let made = try #require(store.deck(deck.id)?.cards.suffix(2).map(\.id))
        store.recordReview(of: made[0], rating: .good, comesBack: false)
        conversation.edit(conversation.chat.messages[0].id)
        conversation.draft = "Explain"
        conversation.send(undoing: true) { _ in false }
        await kit.settle()
        #expect(questions.contains("One") && !questions.contains("Two"))
        #expect(conversation.chat.messages[0].notes.map(\.text) == ["Undone: made 1 card", "Kept, as you've changed it since: made 1 card"])
        // The tutor hears about the one that's left.
        let request = json(kit.server.requests[2].body)
        #expect(request.contains(made[0].uuidString) && !request.contains(made[1].uuidString))
        // That can't be undone either, so it isn't asked about.
        conversation.edit(conversation.chat.messages[0].id)
        conversation.send(hasSeenAnswer: false)
        #expect(conversation.undoQuestion == nil)
    }

    /// An answer that was stopped or failed halfway has done things too.
    @Test func whatAnUnfinishedAnswerDidCounts() async throws {
        let kit = try kit(.calls(add("One")), .failing(500, "Busy"), .says("New.")), conversation = kit.tutor.conversation
        await kit.ask("Make a card")
        guard case .failed = conversation.state else { Issue.record("It should have failed"); return }
        conversation.edit(conversation.chat.messages[0].id)
        conversation.send(hasSeenAnswer: false)
        #expect(conversation.undoQuestion?.done.map(\.text) == ["Made 1 card"])
        conversation.send(undoing: true) { _ in false }
        await kit.settle()
        #expect(!questions.contains("One") && conversation.chat.messages.map(\.text) == ["Make a card", "New."])
    }

    /// What was noted about the learner came from the message that's gone. They aren't asked, as the chat never said that it was.
    @Test func testResultsAreUndoneWithoutAsking() async throws {
        let topic = store.topic(named: "what a cycle is")
        store.record(.right, for: topic.id)
        let before = try #require(store.topic(topic.id))
        let result = ("record_topic_result", json(["topic_id": .string(topic.id.uuidString), "result": "wrong", "question": "What is a cycle?"]))
        let kit = try kit(.says("What is a cycle?"), .calls(result), .says("Not quite."), .says("Right.")), conversation = kit.tutor.conversation
        await kit.ask("Test me")
        await kit.ask("A line")
        #expect(store.topic(topic.id)?.results.count == 2)
        conversation.edit(conversation.chat.messages[2].id)
        conversation.draft = "A closed path"
        conversation.send(hasSeenAnswer: false)
        #expect(conversation.undoQuestion == nil && conversation.isAnswering)
        await kit.settle()
        #expect(conversation.chat.messages[2].notes.isEmpty && store.topic(topic.id) == before && kit.answers == ["What is a cycle?", "Right."])
    }

    /// Claude asks for the app's tools in another way, and that counts just the same.
    @Test func itWorksWithClaude() async throws {
        let claude = FakeClaude([.uses([add("One")]), .says(["Made."])], [.says(["Again."])], [.says(["New."])])
        let kit = try TutorKit(FakeGemini(), store: store, claude: claude.code), conversation = { kit.tutor.conversation }
        kit.settings.set(TutorModel.sonnet.rawValue, forKey: TutorModel.storageKey)
        kit.tutor.follow(card.id)
        await kit.ask("Make a card")
        conversation().regenerate(hasSeenAnswer: nil)
        await kit.settle()
        #expect(kit.answers == ["Again."] && claude.requests[1].text.contains("don't do it again") && !claude.requests[1].text.contains("Made."))
        conversation().edit(conversation().chat.messages[0].id)
        conversation().draft = "Explain"
        // It was made for the answer before, and is still from this message.
        conversation().send(hasSeenAnswer: false)
        #expect(conversation().undoQuestion?.done.map(\.text) == ["Made 1 card"])
        conversation().send(undoing: true) { _ in false }
        await kit.settle()
        #expect(kit.answers == ["New."] && !questions.contains("One") && !claude.requests[2].text.contains("don't do it again"))
    }

    // MARK: Copying

    @Test func messagesAreCopiedAsTheyWereWritten() async throws {
        let kit = try kit(.says("It's **$n$**.")), picture = try #require(store.pictures.add(TestImage.data(40, 20)))
        kit.tutor.conversation.draftPictures = [picture]
        await kit.ask("")
        let messages = kit.tutor.conversation.chat.messages
        kit.tutor.copy(messages[1])
        #expect(kit.board.string(forType: .string) == "It's **$n$**.")
        kit.tutor.copy(messages[0])
        #expect(kit.board.string(forType: .string) == nil && Pasted.isAvailable(on: kit.board))
    }

    // MARK: What changed

    @Test func changesAreFoundAndPutBack() throws {
        let before = store.library
        let new = store.createDeck("Trees"), folder = store.createFolder("Maths")
        let made = store.addCards([CardText(front: [Block(.title, "New")], back: [Block(.title, "Card")])], toDeck: new.id)[0]
        store.write(CardText(front: [Block(.title, "What's a tree?")], back: card.back), of: card.id, by: .tutor)
        store.setNames([card.id: "Trees"])
        let leaf = try #require(store.deck(deck.id)?.cards.last)
        store.deleteCard(leaf.id)
        let topic = store.topic(named: "what a cycle is")
        store.record(.wrong, for: topic.id)
        let changes = LibraryChange.between(before, store.library)
        #expect(changes.count == 6)
        #expect(changes.summary.map(\.text) == [
            "Made 1 card", "Edited 1 card", "Made the folder “Maths”", "Made the deck “Trees”", "Deleted “What is a leaf?”", "Noted what you know about 1 topic"
        ])
        // They're saved with the chat.
        let saved = try JSONDecoder().decode([LibraryChange].self, from: JSONEncoder().encode(changes))
        #expect(saved == changes)

        #expect(store.undo(saved).isEmpty)
        #expect(store.decks.map(\.id) == before.decks.map(\.id) && store.folders == before.folders && store.library.topics.isEmpty)
        let cards = try #require(store.deck(deck.id)?.cards)
        #expect(cards.map(\.question) == ["What is a tree?", "What is a leaf?"] && cards[0].name == nil)
        // The card it made can still be had back.
        #expect(store.binnedItems.flatMap(\.cards).map(\.id) == [made])
        #expect(changes.allSatisfy { store.standing(of: $0) == .gone || store.standing(of: $0) == .changed } && !store.folders.contains { $0.id == folder.id })
    }

    @Test func whatTheLearnerDidSinceStays() throws {
        let before = store.library
        let ids = store.addCards(["Rated", "Edited", "Untouched"].map { CardText(front: [Block(.title, $0)], back: [Block(.title, "A")]) }, toDeck: deck.id)
        store.write(CardText(front: [Block(.title, "By the tutor")], back: card.back), of: card.id, by: .tutor)
        let changes = LibraryChange.combined(LibraryChange.between(before, store.library))
        store.recordReview(of: ids[0], rating: .good, comesBack: false)
        store.write([Block(.title, "Edited by me")], on: .front, of: ids[1])
        store.write([Block(.title, "By me")], on: .front, of: card.id)
        #expect(store.undo(changes).count == 3)
        #expect(questions == ["By me", "What is a leaf?", "Rated", "Edited by me"])
    }

    /// The tutor writes, then the learner, then the tutor again: undoing both leaves what the learner wrote.
    @Test func undoingGoesBackToWhatTheLearnerWrote() throws {
        func change(_ text: String, by author: CardHistory.Author) -> [LibraryChange] {
            let before = store.library
            store.write(CardText(front: [Block(.title, text)], back: card.back), of: card.id, by: author)
            return LibraryChange.between(before, store.library)
        }
        var changes = change("First", by: .tutor)
        _ = change("Mine", by: .you)
        changes += change("Second", by: .tutor)
        #expect(store.undo(LibraryChange.combined(changes)).isEmpty && questions[0] == "Mine")

        // One after the other, they go all the way.
        changes = change("Third", by: .tutor) + change("Fourth", by: .tutor)
        #expect(LibraryChange.combined(changes).count == 1)
        #expect(store.undo(LibraryChange.combined(changes)).isEmpty && questions[0] == "Mine")
    }
}

/// With real clicks, along with the other tests that click.
extension TypingTests {
    @MainActor
    final class RowKit {
        let kit: TutorKit
        let screen: StudyScreen
        /// The pointer's window.
        var window: PointerWindow { screen.window as! PointerWindow }

        init(_ server: FakeGemini, hovers: Bool = true) async throws {
            let store = LibraryStore(fileURL: nil), deck = store.createDeck("Graphs")
            let id = store.addCards([CardText(front: [Block(.title, "How long does BFS take?")], back: [Block(.title, "O(n + m)")])], toDeck: deck.id)[0]
            store.setPrerequisites([], of: id)
            kit = try TutorKit(server, store: store)
            screen = try await StudyScreen(store: store, deck: deck.id, tutor: kit.tutor, hovers: hovers)
            try await screen.press("j", code: 38, .command)
            try await screen.settle(700)
        }

        /// From the top left of the window.
        func place(of label: String) throws -> CGRect {
            let frame = window.convertFromScreen(try #require(screen.find(label), "\(label)").frame)
            return CGRect(x: frame.minX, y: window.contentView!.frame.height - frame.maxY, width: frame.width, height: frame.height)
        }

        func hover(_ label: String) async throws {
            let place = try place(of: label)
            try await window.hover(at: CGPoint(x: place.midX, y: place.midY))
        }
    }

    @Test func theLastAnswerCanBeCopiedAndWrittenAgain() async throws {
        defer { window.close() }
        let row = try await RowKit(FakeGemini(.says("It takes linear time."), .says("O of n plus m."), .says("Linear, in short.")), hovers: false)
        defer { row.screen.window.close() }
        let screen = row.screen, kit = row.kit
        await kit.ask("How long?")
        #expect(await screen.becomes { screen.find("Copy answer") != nil && screen.find("Write another answer") != nil })
        try await screen.settle(900)
        try await screen.click("Copy answer")
        #expect(kit.board.string(forType: .string) == "It takes linear time.")
        #expect(await screen.becomes { screen.find("Copied") != nil })
        #expect(await screen.becomes { screen.find("Copied") == nil && screen.find("Copy answer") != nil })
        await kit.ask("In symbols?")
        try await screen.settle(900)
        // The one before has no buttons now, as the pointer isn't on it.
        #expect(screen.count("Copy answer") == 1 && screen.count("Write another answer") == 1)
        _ = try Snapshot.draw(screen.window, name: "row")
        try await screen.click("Write another answer")
        #expect(await screen.becomes { kit.answers == ["It takes linear time.", "Linear, in short."] })
    }
}

extension TypingTests {
    /// The time and the dots only come out under the pointer, and the dots open what the answer took.
    @Test func anAnswersUsageOpensFromTheDots() async throws {
        defer { window.close() }
        let row = try await RowKit(FakeGemini(.says("It takes linear time."), .says("O of n plus m.")))
        defer { row.screen.window.close() }
        let screen = row.screen, kit = row.kit
        await kit.ask("How long?")
        await kit.ask("In symbols?")
        try await screen.settle(2500)
        #expect(screen.find("AI usage") == nil && screen.count("Copy answer") == 1)

        // On the last one, its other buttons are there already.
        try await row.hover("Write another answer")
        #expect(await screen.becomes { screen.find("AI usage") != nil })
        _ = try Snapshot.draw(screen.window, name: "hover-last")
        try await screen.click("AI usage")
        #expect(await screen.becomes { screen.find("View AI usage") != nil })
        try await screen.settle(500)
        #expect(screen.find("Input, 1,000 tokens") != nil && screen.find("Output, 200 tokens") != nil)
        _ = try Snapshot.draw(screen.window, name: "usage-open")
        // Escape closes only that.
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.find("View AI usage") == nil })
        #expect(screen.find("Message to the tutor") != nil)

        // An earlier one has its own, without the button for another answer.
        let place = try row.place(of: "It takes linear time.")
        try await row.window.hover(at: CGPoint(x: place.midX, y: place.midY))
        #expect(await screen.becomes { screen.count("Copy answer") == 2 && screen.count("AI usage") == 1 })
        #expect(screen.count("Write another answer") == 1)
        _ = try Snapshot.draw(screen.window, name: "hover-earlier")
        try await screen.click("AI usage")
        #expect(await screen.becomes { screen.find("View AI usage") != nil })
        try await screen.settle(500)
        _ = try Snapshot.draw(screen.window, name: "usage-earlier")
        try await screen.click("View AI usage")
        #expect(await screen.becomes { screen.find("Close usage") != nil && screen.find("View AI usage") == nil })
    }
}

extension TypingTests {
    /// The learner's own messages have a time and two buttons under the pointer, and a changed one is sent from the box.
    @Test func aMessageIsChangedInTheBox() async throws {
        defer { window.close() }
        let row = try await RowKit(FakeGemini(.says("It takes linear time."), .says("O of n plus m."), .says("It takes n squared.")))
        defer { row.screen.window.close() }
        let screen = row.screen, kit = row.kit, conversation = kit.tutor.conversation
        await kit.ask("How long does it take with a list?")
        await kit.ask("In symbols?")
        try await screen.settle(2500)
        #expect(screen.find("Edit message") == nil && screen.find("Copy message") == nil)
        try await row.hover("You: How long does it take with a list?")
        #expect(await screen.becomes { screen.count("Edit message") == 1 && screen.count("Copy message") == 1 })
        _ = try Snapshot.draw(screen.window, name: "hover-mine")
        try await screen.click("Copy message")
        #expect(kit.board.string(forType: .string) == "How long does it take with a list?")
        try await screen.click("Edit message")
        #expect(await screen.becomes { conversation.draft == "How long does it take with a list?" && screen.find("Cancel editing") != nil })
        try await screen.settle(400)
        _ = try Snapshot.draw(screen.window, name: "editing")

        // Escape only leaves the message as it was.
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { conversation.editing == nil && conversation.draft.isEmpty && screen.find("Cancel editing") == nil })
        #expect(screen.find("Message to the tutor") != nil && conversation.chat.messages.count == 4)

        // The box has the keyboard, so it can be changed and sent at once.
        try await row.hover("You: How long does it take with a list?")
        #expect(await screen.becomes { screen.find("Edit message") != nil })
        try await screen.click("Edit message")
        #expect(await screen.becomes { screen.window.firstResponder is Composer.Field })
        try await screen.settle(300)
        try await screen.press("!")
        #expect(await screen.becomes { conversation.draft == "How long does it take with a list?!" })
        try await screen.press("\r", code: 36, .command)
        #expect(await screen.becomes { conversation.chat.messages.map(\.text) == ["How long does it take with a list?!", "It takes n squared."] })
        try await screen.settle(1500)
        _ = try Snapshot.draw(screen.window, name: "edited")
    }
}

extension TypingTests {
    /// Before a changed message goes out, the learner is asked what to do about the cards that came from it.
    @Test func theLearnerIsAskedBeforeItsSent() async throws {
        defer { window.close() }
        let server = FakeGemini(), row = try await RowKit(server, hovers: false), screen = row.screen, kit = row.kit
        defer { screen.window.close() }
        let conversation = kit.tutor.conversation, deck = try #require(screen.session.deckID)
        server.add(.calls(("add_cards", #"{"deck_id":"\#(deck.uuidString)","cards":[{"front":[{"kind":"title","text":"New"}],"back":[{"kind":"title","text":"A"}]}]}"#)))
        server.add(.says("Made it."))
        server.add(.says("It visits each edge once."))
        await kit.ask("Make a card")
        conversation.edit(conversation.chat.messages[0].id)
        conversation.draft = "Explain it"
        try await screen.settle(1500)
        try await screen.click("Send")
        #expect(await screen.becomes { screen.find("Undo and send") != nil && screen.find("Keep and send") != nil })
        try await screen.settle(400)
        _ = try Snapshot.draw(screen.window, name: "undo-question")
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.find("Undo and send") == nil && conversation.editing != nil })
        try await screen.click("Send")
        #expect(await screen.becomes { screen.find("Undo and send") != nil })
        try await screen.settle(400)
        try await screen.click("Undo and send")
        #expect(await screen.becomes { conversation.chat.messages.map(\.text) == ["Explain it", "It visits each edge once."] })
        #expect(kit.store.deck(deck)?.cards.count == 1)
        try await screen.settle(2500)
        #expect(screen.find("Undone: made 1 card") != nil)
        _ = try Snapshot.draw(screen.window, name: "undone")
    }
}
