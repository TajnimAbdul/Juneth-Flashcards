import Foundation
import MCP
import SwiftUI
import Testing
@testable import JunethFlashcard

/// What the tutor does in the app when the learner asks for it.
@MainActor
struct TutorToolTests {
    private let store = LibraryStore(fileURL: nil)
    private let deck: Deck
    private let card: Card

    init() throws {
        deck = store.createDeck("Graphs")
        card = try #require(store.card(store.addCards([
            CardText(front: [Block(.title, "What is a tree?")], back: [Block(.title, "Connected, no cycles")]),
            CardText(front: [Block(.title, "What is a leaf?")], back: [Block(.title, "Degree 1")])
        ], toDeck: deck.id)[0]))
    }

    private func kit(_ replies: FakeGemini.Reply...) throws -> TutorKit {
        let server = FakeGemini()
        replies.forEach(server.add)
        let kit = try TutorKit(server, store: store)
        kit.tutor.follow(card.id)
        return kit
    }

    private func json(_ value: Value) -> String { String(decoding: try! JSONEncoder().encode(value), as: UTF8.self) }
    private func title(_ text: String) -> Value { [["kind": "title", "text": .string(text)]] }

    @Test func itHasEveryToolTheConnectorHas() async throws {
        let kit = try kit(.says("Hi."))
        await kit.ask("Hi")
        let tools = try #require(kit.server.requests.first).tools.compactMap(\.objectValue)
        #expect(tools.count >= LibraryTools.all.count)
        for tool in LibraryTools.all {
            let mine = try #require(tools.first { $0["name"]?.stringValue == tool.name })
            #expect(mine["type"] == "function" && mine["parameters"] == tool.inputSchema && mine["description"]?.stringValue == tool.description)
        }
        // It's told how a card is written.
        #expect(kit.server.requests.first?.body.objectValue?["system_instruction"]?.stringValue?.contains(CardFormat.guide) == true)
    }

    @Test func itAddsAndEditsWithoutAsking() async throws {
        let cards: Value = ["deck_id": .string(deck.id.uuidString), "cards": [["front": title("What is a forest?"), "back": title("Trees")]]]
        let edit: Value = ["card_id": .string(card.id.uuidString), "revision": 1, "back": title("Connected, without cycles")]
        let kit = try kit(.calls(("add_cards", json(cards)), ("edit_card", json(edit)), saying: "On it."), .says("Done."), .says("Yes."))
        await kit.ask("Add a card on forests, and fix this one")

        #expect(store.deck(deck.id)?.cards.map(\.title) == ["What is a tree?", "What is a leaf?", "What is a forest?"])
        #expect(store.card(card.id)?.back.first?.text.string == "Connected, without cycles")
        // The history says who did it, so it can be taken back.
        #expect(store.versions(of: card.id).first?.summary == "Tutor · Answer")
        let message = try #require(kit.tutor.conversation.chat.messages.last)
        #expect(message.text == "On it.\n\nDone." && message.notes.map(\.text) == ["Added 1 card to “Graphs”", "Edited the card “What is a tree?”"])

        let request = kit.server.requests[1]
        #expect(request.results.map(\.name) == ["add_cards", "edit_card"] && request.results.allSatisfy { !$0.isError })
        #expect(request.steps.compactMap(\.objectValue).filter { $0["type"] == "function_result" }.map { $0["call_id"] } == ["call0", "call1"])
        // Each call goes back along with its result, and its signature.
        #expect(request.steps.compactMap { $0.objectValue?["type"]?.stringValue } == ["user_input", "thought", "model_output", "function_call", "function_call", "function_result", "function_result"])
        // Its own change isn't news to it.
        await kit.ask("Thanks")
        #expect(kit.server.requests.last?.said.contains { $0.contains("has been changed") } == false)
    }

    @Test func deletingWaitsForAYes() async throws {
        let call = json(["card_id": .string(card.id.uuidString)])
        for isYes in [false, true] {
            let kit = try kit(.calls(("delete_card", call)), .says("All right."))
            kit.tutor.conversation.draft = "Delete this card"
            kit.tutor.conversation.send(hasSeenAnswer: false)
            for _ in 0..<200 where kit.tutor.conversation.question == nil { try await Task.sleep(for: .milliseconds(10)) }
            #expect(kit.tutor.conversation.question?.things == ["the card “What is a tree?”"])
            try await Task.sleep(for: .milliseconds(80))
            #expect(store.card(card.id) != nil && kit.server.requests.count == 1)
            kit.tutor.conversation.decide(isYes)
            await kit.settle()
            #expect((store.card(card.id) == nil) == isYes)
            let result = try #require(kit.server.requests.last?.results.last)
            #expect(result.isError != isYes && result.text.contains(isYes ? "Recently deleted" : "said no"))
            #expect(kit.tutor.conversation.chat.messages.last?.notes.map(\.text) == (isYes ? ["Deleted the card “What is a tree?”"] : []))
        }
        #expect(store.binnedItems.count == 1)
    }

    @Test func severalDeletionsAreOneQuestion() async throws {
        let folder = store.createFolder("Old")
        store.moveDeck(deck.id, to: folder.id)
        let other = store.createDeck("Spare")
        let kit = try kit(.calls(
            ("delete_folder", json(["folder_id": .string(folder.id.uuidString)])), ("delete_deck", json(["deck_id": .string(other.id.uuidString)])),
            ("delete_deck", json(["deck_id": .string(UUID().uuidString)]))
        ), .says("Gone."))
        kit.tutor.conversation.draft = "Tidy up"
        kit.tutor.conversation.send(hasSeenAnswer: false)
        for _ in 0..<200 where kit.tutor.conversation.question == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(kit.tutor.conversation.question?.things == ["the folder “Old” with 1 deck", "the deck “Spare” with 0 cards"])
        kit.tutor.conversation.decide(true)
        await kit.settle()
        #expect(!store.folders.contains { $0.id == folder.id } && store.deck(other.id) == nil && store.deck(deck.id) == nil)
        #expect(kit.server.requests.last?.results.map(\.isError) == [false, false, true])
    }

    @Test func stoppingAtTheQuestionDeletesNothing() async throws {
        let kit = try kit(.calls(("delete_card", json(["card_id": .string(card.id.uuidString)]))), .says("Fine."))
        kit.tutor.conversation.draft = "Delete it"
        kit.tutor.conversation.send(hasSeenAnswer: false)
        for _ in 0..<200 where kit.tutor.conversation.question == nil { try await Task.sleep(for: .milliseconds(10)) }
        kit.tutor.conversation.stop()
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.card(card.id) != nil && kit.tutor.conversation.question == nil && !kit.tutor.conversation.isAnswering)
        // A call that never got a result isn't sent again, as Gemini would refuse it.
        await kit.ask("Never mind")
        #expect(kit.answers == ["Fine."] && kit.server.requests.last?.steps.contains { $0.objectValue?["type"] == "function_call" } == false)
    }

    @Test func whatWasDoneBeforeAFailureIsntDoneTwice() async throws {
        let make = json(["title": "Flows"])
        let kit = try kit(.calls(("create_deck", make)), .failing(503, "Busy"), .says("There."))
        await kit.ask("Make a deck")
        #expect(kit.tutor.conversation.state == .failed(try #require(Gemini.Failure.busy.errorDescription)))
        #expect(kit.tutor.conversation.notes.map(\.text) == ["Made the deck “Flows”"])
        kit.tutor.conversation.tryAgain()
        await kit.settle()
        #expect(store.decks.filter { $0.title == "Flows" }.count == 1)
        #expect(kit.tutor.conversation.chat.messages.last?.notes.count == 1 && kit.answers == ["There."])
        #expect(kit.server.requests.last?.results.map(\.name) == ["create_deck"])
    }

    @Test func aMistakeInAToolIsToldToGemini() async throws {
        let kit = try kit(.calls(("read_card", json(["card_id": "nonsense"])), ("no_such_tool", "{}")), .says("Hm."))
        await kit.ask("Read it")
        let results = try #require(kit.server.requests.last).results
        #expect(results.allSatisfy(\.isError) && results[0].text.contains("isn't an ID"))
    }

    @Test func itCantGoOnForEver() async throws {
        let server = FakeGemini()
        for _ in 0..<40 { server.add(.calls(("list_decks", "{}"))) }
        let kit = try TutorKit(server, store: store)
        kit.tutor.follow(nil)
        await kit.ask("Loop")
        #expect(server.requests.count == 30)
        #expect(kit.tutor.conversation.state == .failed("The tutor couldn't finish this. Try asking for less at once."))
    }

    // MARK: Mastery

    @Test func cardsAreReadWithHowWellTheyreKnown() throws {
        let tools = LibraryTools(store: store)
        func study(_ tool: String, _ arguments: [String: Value]) throws -> [String: Value] {
            let reply = tools.run(ToolCall(tool: tool, arguments: arguments))
            #expect(!reply.isError)
            let value = try JSONDecoder().decode(Value.self, from: Data(reply.text.utf8)).objectValue
            return try #require((value?["cards"]?.arrayValue?.first?.objectValue ?? value)?["study"]?.objectValue)
        }
        let id: [String: Value] = ["card_id": .string(card.id.uuidString)]
        #expect(try study("read_card", id) == ["never_rated": true])
        store.recordReview(of: card.id, rating: .again, comesBack: true)
        store.recordReview(of: card.id, rating: .good, comesBack: false)
        let one = try study("read_card", id), known = try #require(store.card(card.id))
        #expect(one["mastery_percent"]?.intValue == Int((known.mastery.progress * 100).rounded()) && one["times_rated"] == 2)
        #expect(one["last_rating"] == "Good" && one["ratings"]?.arrayValue?.compactMap { $0.objectValue?["rating"]?.stringValue } == ["Again", "Good"])
        #expect((one["chance_of_remembering_percent"]?.intValue ?? 0) > 90)
        let inDeck = try study("read_deck", ["deck_id": .string(deck.id.uuidString)])
        #expect(inDeck["last_rating"] == "Good" && inDeck["ratings"] == nil)
    }

    @Test(arguments: [ColorScheme.light, .dark]) func theQuestionAndWhatWasDone(scheme: ColorScheme) async throws {
        let cards: Value = ["deck_id": .string(deck.id.uuidString), "cards": [["front": title("What is a forest?"), "back": title("Trees")]]]
        let kit = try kit(.calls(("add_cards", json(cards)), ("create_folder", json(["title": "Term 2"])), saying: "I'll make those."), .says("Both are there."), .calls(
            ("delete_card", json(["card_id": .string(card.id.uuidString)])), ("delete_deck", json(["deck_id": .string(deck.id.uuidString)])), saying: "I'll clear these out."
        ))
        await kit.ask("Add a card on forests and a folder for term 2")
        kit.tutor.conversation.draft = "Now delete this card and the deck"
        kit.tutor.conversation.send(hasSeenAnswer: false)
        for _ in 0..<200 where kit.tutor.conversation.question == nil { try await Task.sleep(for: .milliseconds(10)) }
        let look = ChatLook(scheme)
        let panel = TutorPanel(tutor: kit.tutor, look: look, isWriting: .constant(false), hasSeenAnswer: { false }, openSettings: {}, close: {})
            .padding(12).background(look.back.mixed(with: look.ink, 0.12).color())
        #expect(try await Snapshot.draw(panel, CGSize(width: 440, height: 640), scheme, name: "delete").colors > 6)
        kit.tutor.conversation.decide(false)
        await kit.settle()
    }
}
