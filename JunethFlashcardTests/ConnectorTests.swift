import Foundation
import MCP
import Testing
@testable import JunethFlashcard

/// Calls the tools as Claude does. The library is always in memory.
@MainActor
struct ConnectorTests {
    private final class Clock { var now = Date(timeIntervalSince1970: 1_790_000_000) }

    private let clock: Clock
    private let store: LibraryStore

    init() {
        let clock = Clock()
        self.clock = clock
        store = LibraryStore(fileURL: nil, now: { clock.now })
    }

    /// What a tool gives back.
    private func call(_ tool: String, _ arguments: [String: Value] = [:], _ location: SourceLocation = #_sourceLocation) throws -> [String: Value] {
        let reply = LibraryTools(store: store).run(ToolCall(tool: tool, arguments: arguments))
        #expect(!reply.isError, "\(reply.text)", sourceLocation: location)
        return try #require(JSONDecoder().decode(Value.self, from: Data(reply.text.utf8)).objectValue, sourceLocation: location)
    }

    /// Why a tool refused. Nothing in the library may have changed.
    private func refusal(_ tool: String, _ arguments: [String: Value] = [:], _ location: SourceLocation = #_sourceLocation) -> String {
        let before = store.library
        let reply = LibraryTools(store: store).run(ToolCall(tool: tool, arguments: arguments))
        #expect(reply.isError, "\(reply.text)", sourceLocation: location)
        #expect(store.library == before, sourceLocation: location)
        return reply.text
    }

    private func id(_ id: UUID) -> Value { .string(id.uuidString) }
    private func side(_ text: String) -> Value { [["kind": "title", "text": .string(text)]] }
    private var deck: Deck { store.decks[0] }
    private var card: Card { store.decks[0].cards[0] }

    // MARK: Reading

    @Test func listsDecksAndFoldersInOrder() throws {
        let folder = store.folders[0]
        let result = try call("list_decks")
        let decks = try #require(result["decks"]?.arrayValue).compactMap(\.objectValue)
        #expect(decks.count == store.decks.count)
        #expect(decks.prefix(4).map { $0["title"]?.stringValue } == ["Data Structures", "Algorithms", "Networking", "Databases"])
        #expect(decks[0]["id"] == id(deck.id) && decks[0]["cards"] == 1 && decks[0]["folder_id"] == nil)
        #expect(decks.last?["folder_id"] == id(folder.id))
        #expect(result["folders"] == [["id": id(folder.id), "title": .string(folder.title), "decks": .int(store.decks(in: folder).count)]])
    }

    @Test func readsADeckInPages() throws {
        let new = store.createDeck("Big")
        _ = store.addCards((1...120).map { CardText(front: [Block(.title, "Q\($0)")]) }, toDeck: new.id)
        _ = store.addBlankCard(toDeck: new.id)
        var titles: [String] = [], offset: Int? = 0, pages = 0
        while let start = offset {
            let page = try call("read_deck", ["deck_id": id(new.id), "offset": .int(start)])
            #expect(page["total"] == 120)
            titles += try #require(page["cards"]?.arrayValue).compactMap { $0.objectValue?["front"]?.arrayValue?[0].objectValue?["text"]?.stringValue }
            offset = page["next_offset"]?.intValue
            pages += 1
        }
        #expect(titles == (1...120).map { "Q\($0)" } && pages == 3)
        #expect(try call("read_deck", ["deck_id": id(new.id), "limit": 2])["cards"]?.arrayValue?.count == 2)
        #expect(try call("read_deck", ["deck_id": id(new.id), "offset": 500])["cards"] == [])

        // Long cards make for shorter pages, but there's always at least one.
        let long = store.createDeck("Long")
        _ = store.addCards((1...3).map { _ in CardText(front: [Block(.title, String(repeating: "a", count: 50_000))]) }, toDeck: long.id)
        let page = try call("read_deck", ["deck_id": id(long.id)])
        #expect(page["cards"]?.arrayValue?.count == 1 && page["next_offset"] == 1)
        #expect(refusal("read_deck", ["deck_id": id(new.id), "limit": 0]).contains("1 to 100"))
        #expect(refusal("read_deck", ["deck_id": id(new.id), "offset": -1]).contains("0 or more"))
    }

    /// Every kind, decoration and style, and all that can go wrong with an odd letter.
    @Test func writingBackWhatWasReadChangesNothing() throws {
        var bullet = Block(.bullet, RichText(runs: [.init(text: "Use "), .init(text: "heapq", styles: .code), .init(text: " é 👩‍👩‍👧", styles: [.bold, .italic])]), decoration: .focus)
        bullet.level = 2
        let front = [Block(.title), Block(.code, "    return 1\n\tx"), bullet] + Block.Weight.allCases.map(Block.separator) + [Block(.body)]
            + Block.Kind.allCases.filter { ![.title, .separator, .bullet, .code].contains($0) }.map { Block($0, "\($0)", decoration: .block) }
        store.write(CardText(front: front, back: [Block(.title, "Answer")]), of: card.id, by: .you)
        let text = card.text, versions = store.versions(of: card.id)

        let read = try call("read_card", ["card_id": id(card.id)])
        #expect(read["deck"] == .string(deck.title) && read["being_written"] == nil)
        let result = try call("edit_card", ["card_id": id(card.id), "revision": try #require(read["revision"]), "front": try #require(read["front"]), "back": try #require(read["back"])])
        #expect(result["changed"] == false && result["revision"] == read["revision"])
        #expect(card.text == text && store.versions(of: card.id) == versions)
    }

    @Test func searchesEveryDeckOrOne() throws {
        let other = store.createDeck("Other")
        let cards = [("A Fibonacci HEAP", "x"), ("Other", "It's a café"), ("Heap", "heap")]
        let ids = store.addCards(cards.map { CardText(front: [Block(.title, $0)], back: [Block(.title, $1)]) }, toDeck: other.id)
        func found(_ text: String, in deck: Deck? = nil) throws -> [String] {
            var arguments: [String: Value] = ["text": .string(text)]
            if let deck { arguments["deck_id"] = id(deck.id) }
            return try #require(call("search_cards", arguments)["cards"]?.arrayValue).compactMap { $0.objectValue?["card_id"]?.stringValue }
        }
        #expect(try found("fibonacci heap") == [ids[0].uuidString])
        #expect(try found("cafe") == [ids[1].uuidString])
        #expect(try found("heap", in: other) == [ids[0].uuidString, ids[2].uuidString])
        #expect(try found("heap", in: deck).allSatisfy { !ids.map(\.uuidString).contains($0) })
        #expect(try found("nothing like this").isEmpty)
        #expect(refusal("search_cards", ["text": "  "]).contains("text"))
    }

    @Test func reportsProgress() throws {
        store.recordReview(of: card.id, rating: .again, comesBack: true)
        store.recordReview(of: card.id, rating: .again, comesBack: true)
        store.recordReview(of: card.id, rating: .good, comesBack: false)
        store.recordReview(of: store.decks[1].cards[0].id, rating: .again, comesBack: true)
        store.addStudyTime(600)
        _ = store.addCards((1...30).map { CardText(front: [Block(.title, "Q\($0)")]) }, toDeck: deck.id)

        let all = try call("study_progress")
        #expect(all["cards"] == .int(store.decks.flatMap(\.cards).count))
        #expect(all["due_today"] == .int(store.dueCards.count) && all["new_cards_held_back"] == .int(store.heldBackCount))
        #expect(store.heldBackCount > 0)
        #expect(all["streak_days"] == 1 && all["study_minutes_today"] == 10 && all["new_cards_a_day"] == "20")
        let forgotten = try #require(all["most_forgotten"]?.arrayValue).compactMap(\.objectValue)
        #expect(forgotten.map { $0["times_rated_again"] } == [2, 1])
        #expect(forgotten[0]["card_id"] == id(card.id))

        let one = try call("study_progress", ["deck_id": id(deck.id)])
        #expect(one["cards"] == 31 && one["never_rated"] == 30 && one["streak_days"] == nil)
        #expect(one["most_forgotten"]?.arrayValue?.count == 1)
        #expect(one["due_today"]!.intValue! + one["new_cards_held_back"]!.intValue! == 30)
        #expect(try call("study_progress", ["deck_id": id(store.createDeck().id)])["mastery_percent"] == 0)
    }

    // MARK: Making

    @Test func makesDecksAndFolders() throws {
        let folder = try #require(call("create_folder", ["title": " Exams "])["id"])
        let made = try call("create_deck", ["title": "Compilers", "folder_id": folder])
        #expect(made["note"] == nil)
        #expect(store.folders.last?.title == "Exams")
        #expect(store.decks(in: store.folders.last!).map(\.title) == ["Compilers"])
        // A second of the same name is made too, and Claude is told.
        let second = try call("create_deck", ["title": "compilers"])
        #expect(second["note"]?.stringValue?.contains("already") == true && second["id"] != made["id"])
        #expect(try call("create_folder", ["title": "Exams"])["note"] != nil)
        #expect(refusal("create_deck", ["title": " "]).contains("title"))
        #expect(refusal("create_deck", ["title": "X", "folder_id": id(UUID())]).contains("no folder"))
    }

    @Test func addsCardsToTheEndWithAHistoryOfTheirOwn() throws {
        let first = deck.cards.count
        let result = try call("add_cards", ["deck_id": id(deck.id), "cards": [["front": side("One"), "back": side("1")], ["front": side("Two")]]])
        #expect(result["added"] == 2)
        let added = Array(deck.cards.dropFirst(first))
        #expect(added.map(\.title) == ["One", "Two"] && added[1].back.isBlank)
        #expect(result["card_ids"] == .array(added.map { id($0.id) }))
        #expect(added.allSatisfy { $0.isNew && $0.createdOn == clock.now })
        for card in added { #expect(store.versions(of: card.id).map(\.author) == [.claude]) }
    }

    @Test func theDailyLimitHoldsForClaudesCards() throws {
        let cards = Value.array((1...100).map { ["front": side("Q\($0)")] })
        #expect(try call("add_cards", ["deck_id": id(deck.id), "cards": cards])["added"] == 100)
        #expect(store.dueCards.count(where: \.isNew) == 20)
    }

    @Test func addsNoneOfTheCardsIfOneIsWrong() {
        func refused(_ cards: Value) -> String { refusal("add_cards", ["deck_id": id(deck.id), "cards": cards]) }
        let good: Value = ["front": side("Good")]
        #expect(refused([good, good, ["front": side(" ")]]).contains("Card 3"))
        #expect(refused([["back": side("Only an answer")]]).contains("no front"))
        #expect(refused([good, ["front": side("Q"), "hint": "H"]]).contains("hint"))
        #expect(refused([]).contains("at least one"))
        #expect(refused(.array(Array(repeating: good, count: 101))).contains("101"))
        #expect(refusal("add_cards", ["deck_id": id(deck.id)]).contains("cards"))
    }

    @Test(arguments: [
        ([["kind": "poem", "text": "x"]], "poem"),
        ([["text": "x"]], "no kind"),
        ([["kind": "body", "text": "x"]], "first block must be a title"),
        ([["kind": "code", "text": "x"]], "first block must be a title"),
        ([["kind": "separator"]], "first block must be a title"),
        ([["kind": "title", "text": "x"], ["kind": "title", "text": "y"]], "block 2"),
        ([["kind": "title", "text": "x"], ["kind": "body"]], "no text"),
        ([["kind": "title", "text": [["text": "x", "styles": ["underline"]]]]], "bold, italic and code"),
        ([["kind": "title", "text": "x", "decoration": "sparkles"]], "sparkles"),
        ([["kind": "title", "text": "x", "color": "red"]], "color"),
        ([["kind": "title", "text": "x"], ["kind": "bullet", "text": "y", "level": 3]], "level"),
        ([["kind": "title", "text": "x"], ["kind": "body", "text": "y", "level": 1]], "Only a bullet".lowercased()),
        ([["kind": "title", "text": "x"], ["kind": "separator", "text": "y"]], "separator"),
        ([["kind": "title", "text": "x"], ["kind": "separator", "weight": "huge"]], "huge"),
        ([["kind": "title", "text": 5]], "text must be"),
        ("Just a string", "list of blocks")
    ] as [(Value, String)]) func refusesWhatACardCantHave(front: Value, reason: String) {
        #expect(refusal("add_cards", ["deck_id": id(deck.id), "cards": [["front": front]]]).localizedCaseInsensitiveContains(reason))
        #expect(refusal("edit_card", ["card_id": id(card.id), "revision": .int(card.revision), "front": front]).localizedCaseInsensitiveContains(reason))
    }

    // MARK: Changing

    @Test func editsOneSideOrBothAsOneVersion() throws {
        let old = card
        let first = try call("edit_card", ["card_id": id(card.id), "revision": .int(card.revision), "front": side("New question")])
        #expect(card.front.map(\.text.string) == ["New question"] && card.back == old.back)
        #expect(first["revision"] == .int(old.revision + 1) && first["changed"] == true)
        _ = try call("edit_card", ["card_id": id(card.id), "revision": try #require(first["revision"]), "front": side("Newer"), "back": side("Answer")])
        #expect(store.versions(of: card.id).map(\.author) == [.claude, .claude, .you])
        #expect(store.versions(of: card.id)[0].sides == [.front, .back])
        #expect(card.schedule == old.schedule)
        // The answer can be cleared, but not the question.
        _ = try call("edit_card", ["card_id": id(card.id), "revision": .int(card.revision), "back": []])
        #expect(card.back.isBlank)
        #expect(refusal("edit_card", ["card_id": id(card.id), "revision": .int(card.revision), "front": []]).contains("nothing on it"))
        #expect(refusal("edit_card", ["card_id": id(card.id), "revision": .int(card.revision)]).contains("both"))
    }

    @Test func refusesAnEditToACardThatHasChanged() throws {
        let revision = Value.int(card.revision)
        store.write([Block(.title, "The user's own")], on: .front, of: card.id)
        let reason = refusal("edit_card", ["card_id": id(card.id), "revision": revision, "front": side("Claude's")])
        #expect(reason.contains("changed since you read it") && reason.contains("Read it again"))
        #expect(refusal("edit_card", ["card_id": id(card.id), "front": side("Claude's")]).contains("revision"))
    }

    @Test func leavesACardThatsBeingWrittenOnAlone() throws {
        let folder = store.folders[0], inside = try #require(store.decks(in: folder).first { !$0.cards.isEmpty })
        store.cardBeingWritten = inside.cards[0].id
        let writing = inside.cards[0]
        #expect(try call("read_card", ["card_id": id(writing.id)])["being_written"] == true)
        for reason in [
            refusal("edit_card", ["card_id": id(writing.id), "revision": .int(writing.revision), "front": side("X")]),
            refusal("delete_card", ["card_id": id(writing.id)]),
            refusal("delete_deck", ["deck_id": id(inside.id)]),
            refusal("delete_folder", ["folder_id": id(folder.id)])
        ] { #expect(reason.contains("being written") && reason.contains("later")) }
        // The rest of the library is free.
        _ = try call("delete_deck", ["deck_id": id(deck.id)])
        store.cardBeingWritten = nil
        _ = try call("delete_folder", ["folder_id": id(folder.id)])
    }

    @Test func deletingMovesThingsToTheBin() throws {
        let before = store.library, folder = store.folders[0], decks = store.decks(in: folder)
        let gone = deck.cards[0].id, algorithms = store.decks[1]
        #expect(try call("delete_card", ["card_id": id(gone)])["deleted"] != nil)
        _ = try call("delete_deck", ["deck_id": id(algorithms.id)])
        #expect(try call("delete_folder", ["folder_id": id(folder.id)])["decks_deleted_with_it"] == .int(decks.count))
        #expect(store.binnedItems.count == 3)

        // Claude is told where they went.
        for (tool, name, id) in [("read_card", "card_id", gone), ("read_deck", "deck_id", algorithms.id), ("read_deck", "deck_id", decks[0].id), ("read_card", "card_id", algorithms.cards[0].id), ("delete_folder", "folder_id", folder.id)] {
            #expect(refusal(tool, [name: self.id(id)]).contains("Recently deleted"))
        }
        // The deck of a card that was deleted is still there.
        _ = try call("read_deck", ["deck_id": id(deck.id)])
        for item in store.binnedItems { store.restore(item.id) }
        #expect(Set(store.decks) == Set(before.decks))
    }

    @Test func goesByIDsOnly() {
        #expect(refusal("read_card", ["card_id": id(UUID())]).contains("no card"))
        #expect(refusal("read_deck", ["deck_id": .string(deck.title)]).contains("isn't an ID"))
        #expect(refusal("read_deck").contains("deck_id"))
        #expect(refusal("rate_card").contains("no tool"))
    }

    // MARK: Matching blocks

    @Test func anEditKeepsTheBlocksItLeavesAlone() {
        let old = [Block(.title, "What is a heap?"), Block(.body, "A tree kept in an array"), Block(.code, "heapq.heappush(h, 1)"), .separator(.light)]
        let new = [Block(.title, "Heaps"), Block(.code, "heapq.heappush(h, 1)"), Block(.body, "A binary tree kept in an array"), Block(.body, "Something else entirely"), .separator(.heavy)].matched(to: old)
        #expect(new.map(\.id) == [old[0].id, old[2].id, old[1].id, new[3].id, old[3].id])
        #expect(!old.map(\.id).contains(new[3].id))
        #expect(Set(new.map(\.id)).count == new.count)
    }

    // MARK: Through the server

    /// The whole way there: a client, the server, the socket and the app's side of it.
    @Test func answersAClientThroughTheSocket() async throws {
        let store = store
        LibraryLink.listen { LibraryTools(store: store).run($0) }
        let server = await Connector.makeServer { try LibraryLink.send($0) }
        let (near, far) = InMemoryTransport.makePair()
        try await server.start(transport: far)
        let client = Client(name: "tests", version: "1")
        try await client.connect(transport: near)

        let tools = try await client.listTools().tools
        #expect(tools.map(\.name) == LibraryTools.all.map(\.name) && tools.count == 12)
        for tool in tools {
            // Each is one that the app knows, and says whether it changes anything.
            let reply = LibraryTools(store: store).run(ToolCall(tool: tool.name))
            #expect(!reply.text.contains("There's no tool"))
            #expect((tool.annotations.readOnlyHint ?? false) == ["list_decks", "read_deck", "read_card", "search_cards", "study_progress"].contains(tool.name))
        }

        let made = try await client.callTool(name: "create_deck", arguments: ["title": "Through the socket"])
        #expect(made.isError != true && store.decks.contains { $0.title == "Through the socket" })
        let refused = try await client.callTool(name: "read_deck", arguments: ["deck_id": "x"])
        #expect(refused.isError == true)

        // Several chats at once.
        let deck = try #require(store.decks.last { $0.title == "Through the socket" })
        let card: Value = ["front": side("Q")]
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<20 {
                group.addTask { _ = try await client.callTool(name: "add_cards", arguments: ["deck_id": .string(deck.id.uuidString), "cards": [card]]) }
            }
            try await group.waitForAll()
        }
        #expect(store.deck(deck.id)?.cards.count == 20)

        // Nothing gets in without the key.
        try "wrong".write(toFile: NSHomeDirectory() + "/mcp.key", atomically: true, encoding: .utf8)
        #expect(throws: LibraryLink.Failure.self) { try LibraryLink.send(ToolCall(tool: "list_decks")) }
        await client.disconnect()
        await server.stop()
    }
}

/// What the study screen does when Claude changes the cards on it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ConnectorStudyTests {
    private let store = LibraryStore(fileURL: nil)

    private func makeDeck(_ titles: String...) -> Deck.ID {
        let deck = store.createDeck("Studied")
        _ = store.addCards(titles.map { CardText(front: [Block(.title, $0)], back: [Block(.title, "Answer")]) }, toDeck: deck.id)
        return deck.id
    }

    private func call(_ tool: String, _ arguments: [String: Value]) {
        let reply = LibraryTools(store: store).run(ToolCall(tool: tool, arguments: arguments))
        #expect(!reply.isError, "\(reply.text)")
    }

    private func id(_ id: UUID) -> Value { .string(id.uuidString) }

    @Test func theNextCardComesUpWhenOneIsDeleted() async throws {
        let deck = makeDeck("A", "B", "C"), screen = try await StudyScreen(store: store, deck: deck)
        defer { screen.window.close() }
        let ids = screen.session.queue
        call("delete_card", ["card_id": id(ids[1])])
        try await screen.settle()
        #expect(screen.session.queue == [ids[0], ids[2]] && screen.session.activeID == ids[0])
        call("delete_card", ["card_id": id(ids[0])])
        try await screen.settle()
        #expect(screen.session.queue == [ids[2]] && screen.session.activeID == ids[2])
        #expect(!screen.hasLeft)
    }

    @Test func leavesWhenTheDeckIsDeleted() async throws {
        let deck = makeDeck("A"), screen = try await StudyScreen(store: store, deck: deck)
        defer { screen.window.close() }
        call("delete_deck", ["deck_id": id(deck)])
        try await screen.settle()
        #expect(screen.hasLeft)
        #expect(store.binnedItems.first?.cards.map(\.title) == ["A"])
    }

    @Test func addedCardsJoinTheDeckButNotAReview() async throws {
        let deck = makeDeck("A", "B"), screen = try await StudyScreen(store: store, deck: deck)
        defer { screen.window.close() }
        let first = screen.session.activeID
        call("add_cards", ["deck_id": id(deck), "cards": [["front": [["kind": "title", "text": "C"]]]]])
        try await screen.settle()
        #expect(screen.session.queue.map { store.card($0)?.title } == ["A", "B", "C"] && screen.session.activeID == first)

        let review = try await StudyScreen(store: store)
        defer { review.window.close() }
        let queue = review.session.queue
        call("add_cards", ["deck_id": id(deck), "cards": [["front": [["kind": "title", "text": "D"]]]]])
        try await review.settle()
        #expect(review.session.queue == queue)
        // The deck it's drawn from can go, and the review carries on with the rest.
        call("delete_deck", ["deck_id": id(deck)])
        try await review.settle()
        #expect(!review.hasLeft && review.session.queue.count < queue.count && review.session.queue.allSatisfy { store.card($0) != nil })
    }

    @Test func aCardComesUpInADeckThatWasEmpty() async throws {
        let deck = store.createDeck("Empty").id, screen = try await StudyScreen(store: store, deck: deck)
        defer { screen.window.close() }
        #expect(screen.session.activeID == nil)
        call("add_cards", ["deck_id": id(deck), "cards": [["front": [["kind": "title", "text": "First"]]]]])
        try await screen.settle()
        #expect(screen.session.activeID.flatMap(store.card)?.title == "First")
    }

    @Test func writingOnACardKeepsClaudeOutUntilItsDone() async throws {
        let deck = makeDeck("A"), screen = try await StudyScreen(store: store, deck: deck)
        defer { screen.window.close() }
        let card = try #require(screen.session.activeID.flatMap(store.card))
        let edit = ToolCall(tool: "edit_card", arguments: ["card_id": id(card.id), "revision": .int(card.revision), "front": [["kind": "title", "text": "Claude's"]]])
        try await screen.press("e", code: 14, .command)
        #expect(LibraryTools(store: store).run(edit).isError)
        try await screen.press("e", code: 14, .command)
        #expect(!LibraryTools(store: store).run(edit).isError)
        #expect(store.card(card.id)?.title == "Claude's")
    }
}
