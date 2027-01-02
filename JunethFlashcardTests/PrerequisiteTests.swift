import AppKit
import Foundation
import MCP
import SwiftUI
import Testing
@testable import JunethFlashcard

/// How the app and Gemini work out what to know before a card.
@MainActor
struct PrerequisiteTests {
    private let store = LibraryStore(fileURL: nil)
    private let deck: Deck
    /// "How long does BFS take?" and "What is a queue?"
    private let cards: [Card.ID]

    init() {
        deck = store.createDeck("Graphs")
        cards = store.addCards([("How long does BFS take?", "O(n + m)"), ("What is a queue?", "First in, first out")].map {
            CardText(front: [Block(.title, $0.0)], back: [Block(.title, $0.1)])
        }, toDeck: deck.id)
    }

    /// Gemini's list of what's needed, each with its other names.
    static func needs(_ things: [(String, [String])], teaches: [(String, [String])] = [], pause: Duration = .zero) -> FakeGemini.Reply {
        func list(_ things: [(String, [String])]) -> Value { .array(things.map { ["name": .string($0.0), "other_names": .array($0.1.map { .string($0) })] }) }
        return .says(MemoryTools.json(["prerequisites": list(things), "teaches": list(teaches)]), pause: pause)
    }

    /// Which of them is which item in the list, both counted from 1. The AI sees the list numbered from 101.
    static func matches(_ pairs: (Int, Int)..., taught: [Int] = [], same: [(Int, Int)] = [], renamed: [(Int, String)] = [], title: String = "") -> FakeGemini.Reply {
        let before = PrerequisiteFinder.firstItem - 1
        return .says(MemoryTools.json([
            "matches": .array(pairs.map { ["needed": .int($0.0), "item": .int($0.1 + before)] }), "taught": .array(taught.map { .int($0 + before) }),
            "same": .array(same.map { ["first": .int($0.0 + before), "second": .int($0.1 + before)] }),
            "renamed": .array(renamed.map { ["needed": .int($0.0), "name": .string($0.1)] }), "title": .string(title)
        ]))
    }

    private func names(_ id: Card.ID) -> [String] {
        (store.card(id)?.prerequisites ?? []).compactMap { $0.kind == .card ? store.card($0.id)?.title : store.topic($0.id)?.name }
    }

    @Test func geminiListsThemAndPicksFromWhatTheAppFinds() async throws {
        let bigO = store.topic(named: "what big O means"), server = FakeGemini(), kit = try TutorKit(server, store: store)
        store.record(.right, for: bigO.id)
        server.addForm(Self.needs([("asymptotic notation", ["big O", "O(n)"]), ("FIFO queue", ["queue"]), ("what m means in a graph", ["number of edges"]), ("What M means in a graph", [])]))
        // The topics come first in the list, then the cards, in the order of the library.
        let queue = 2 + (try #require(store.decks.flatMap(\.cards).filter { $0.id != cards[0] }.firstIndex { $0.id == cards[1] }))
        server.addForm(Self.matches((1, 1), (2, queue), (9, 1), (3, 40)))
        try await kit.tutor.prerequisites.find(cards[0])
        #expect(names(cards[0]) == ["what big O means", "What is a queue?", "what m means in a graph"])
        #expect(kit.tutor.prerequisites.states.isEmpty)
        #expect(store.library.topics.last?.otherNames == ["number of edges"])

        // First it only sees the card, then the list, and never the ID of anything.
        let requests = server.formRequests, all = requests.map { $0.said.joined() }
        #expect(requests.count == 2 && server.requests.isEmpty)
        // The basics are never listed, whichever of the two makes the list.
        #expect(all[0].contains(AssumedKnowledge.checklist) && MemoryTools.json(.array(MemoryTools.all)).contains(AssumedKnowledge.summary))
        #expect(all[0].contains("How long does BFS take?") && all[0].contains("O(n + m)") && !all[0].contains("What is a queue?"))
        #expect(all[1].contains("101. Topic: what big O means\n102. Flashcard: ") && all[1].contains("\(queue + 100). Flashcard: What is a queue? → First in, first out") && !all[1].contains(cards[1].uuidString))
        let body = try #require(requests[0].body.objectValue)
        #expect(body["model"] == "gemini-helium" && body["tools"] == nil && body["store"] == false)
        #expect(body["generation_config"] == ["thinking_level": "medium"])
        #expect(body["response_format"]?.objectValue?["mime_type"] == "application/json" && body["response_format"]?.objectValue?["schema"]?.objectValue?["type"] == "object")
        // Both count for the month.
        #expect(abs(kit.tutor.spending.spent(in: kit.clock.now) - 2 * TutorModel.helium.cost(of: .init(input: 1000, output: 100, thought: 100), on: kit.clock.now)) < 1e-9)

        // Where each of them is shown.
        let bank = store.memoryBank
        #expect(store.card(cards[0])?.prerequisites?.map(bank.place) == [.inBank, .card, .notInBank])
        store.setKnown(false, topic: store.library.topics.last!.id)
        #expect(store.memoryBank.place(of: .topic(store.library.topics.last!.id)) == .inBank)
        store.give(bigO.id, card: cards[1])
        #expect(store.memoryBank.place(of: .topic(bigO.id)) == .card)
    }

    /// Whoever wrote the card, as nobody has linked it here.
    @Test func aCardIsLinkedToTheTopicItTeaches() async throws {
        let queues = store.topic(named: "FIFO order"), other = store.topic(named: "adjacency lists"), server = FakeGemini(), kit = try TutorKit(server, store: store)
        store.record(.right, for: queues.id)
        store.setPrerequisites([.topic(queues.id), .topic(other.id)], of: cards[0])
        // It needs nothing, so only topics are looked at. A number that isn't in the list does nothing.
        server.addForm(Self.needs([], teaches: [("first in, first out", ["FIFO", "queue order"])]))
        server.addForm(Self.matches(taught: [1, 9]))
        try await kit.tutor.prerequisites.find(cards[1])
        #expect(store.topic(queues.id)?.cardID == cards[1] && store.topic(other.id)?.cardID == nil && store.card(cards[1])?.prerequisites == [])
        let said = server.formRequests[1].said.joined()
        #expect(said.contains("101. Topic: FIFO order") && !said.contains("Flashcard: ") && said.contains("The new card: What is a queue? → First in, first out") && said.contains("- first in, first out (also: FIFO, queue order)"))

        // What it teaches isn't needed before it, even if Gemini says so. Another card doesn't take the topic over.
        for (card, needed) in [(cards[1], []), (cards[0], [Prerequisite.topic(queues.id)])] {
            server.addForm(Self.needs([("FIFO", [])], teaches: [("FIFO", [])]))
            server.addForm(Self.matches((1, 1), taught: [1]))
            try await kit.tutor.prerequisites.find(card)
            #expect(store.card(card)?.prerequisites == needed && store.topic(queues.id)?.cardID == cards[1])
        }
    }

    @Test func topicsThatAreTheSameBecomeOne() async throws {
        let topics = ["big O", "asymptotic upper bounds", "graphs"].map { store.topic(named: $0) }, server = FakeGemini(), kit = try TutorKit(server, store: store)
        store.record(.right, for: topics[1].id)
        store.setPrerequisites([.topic(topics[0].id), .topic(topics[2].id)], of: cards[1])
        server.addForm(Self.needs([("time complexity", ["big O"])]))
        // It chose the one that goes. A flashcard is never merged, nor a topic with itself.
        server.addForm(Self.matches((1, 1), same: [(1, 2), (2, 1), (3, 3), (3, 4), (1, 70)]))
        try await kit.tutor.prerequisites.find(cards[0])
        #expect(store.library.topics.map(\.name) == ["asymptotic upper bounds", "graphs"])
        #expect(store.card(cards[0])?.prerequisites == [.topic(topics[1].id)] && store.card(cards[1])?.prerequisites == [.topic(topics[1].id), .topic(topics[2].id)])
        #expect(store.topic(topics[1].id)?.otherNames == ["big O"] && store.topics(like: "big O").map(\.id) == [topics[1].id])
    }

    /// A small number is that of something else in the request, such as what the card teaches.
    @Test func aNumberFromTheWrongListDoesNothing() async throws {
        let topic = store.topic(named: "what a database index does"), server = FakeGemini(), kit = try TutorKit(server, store: store)
        store.record(.right, for: topic.id)
        server.addForm(Self.needs([("graphs", [])], teaches: [("running time of BFS", ["O(n + m)"])]))
        server.addForm(.says(#"{"matches":[{"needed":1,"item":1}],"taught":[1],"same":[{"first":1,"second":2}],"renamed":[],"title":""}"#))
        try await kit.tutor.prerequisites.find(cards[0])
        #expect(store.topic(topic.id)?.cardID == nil && names(cards[0]) == ["graphs"])
    }

    @Test func aNameThatGivesTheAnswerAwayIsChanged() async throws {
        let known = store.topic(named: "queues", or: ["waiting lines"]), server = FakeGemini(), kit = try TutorKit(server, store: store)
        server.addForm(.says(#"{"title":"Linear BFS","prerequisites":[{"name":"BFS sees each edge twice","other_names":["edge scans"]},{"name":"FIFO","other_names":[]}],"teaches":[]}"#))
        server.addForm(Self.matches((2, 1), renamed: [(1, "how often BFS looks at an edge"), (7, "x"), (2, " ")], title: "Cost of BFS"))
        try await kit.tutor.prerequisites.find(cards[0])
        #expect(names(cards[0]) == ["how often BFS looks at an edge", "queues"] && store.card(cards[0])?.name == "Cost of BFS")
        #expect(store.topic(known.id)?.name == "queues" && store.library.topics.count == 2)
        // The AI compares by the other names too.
        let said = server.formRequests[1].said.joined()
        #expect(said.contains("101. Topic: queues (also: waiting lines)") && said.contains(#"if "Linear BFS" tells them"#))
    }

    @Test func aCardIsLeftAloneWhileItsWritten() throws {
        let kit = try TutorKit(FakeGemini(), store: store)
        store.cardBeingWritten = cards[0]
        #expect(!kit.tutor.prerequisites.isNeeded(cards[0]) && kit.tutor.prerequisites.isNeeded(cards[1]))
        store.cardBeingWritten = nil
        #expect(kit.tutor.prerequisites.isNeeded(cards[0]))
    }

    @Test func aBigLibraryCostsNoMoreToLookThrough() async throws {
        let subjects = ["sorting", "hashing", "paging", "routing", "parsing", "caching", "locking", "indexing"]
        for number in 0..<100 {
            let deck = store.createDeck("Deck \(number)")
            _ = store.addCards((0..<20).map { CardText(front: [Block(.title, "What does rule \(number * 20 + $0) of \(subjects[$0 % 8]) say?")], back: [Block(.title, "It says what comes after \($0) steps of \(subjects[number % 8]).")]) }, toDeck: deck.id)
        }
        for number in 0..<500 { _ = store.topic(named: "lemma \(number) of \(subjects[number % 8])") }
        _ = store.topic(named: "what big O means")
        let server = FakeGemini(), kit = try TutorKit(server, store: store)
        server.addForm(Self.needs([("time complexity", ["big O", "asymptotic notation"]), ("FIFO", ["first in, first out", "queue"])] + (0..<13).map { ("step \($0) of \(subjects[$0 % 8])", ["rule"]) }))
        server.addForm(Self.matches())
        try await kit.tutor.prerequisites.find(cards[0])
        let list = try #require(server.formRequests.last?.said.joined())
        #expect(list.contains("Topic: what big O means") && list.contains("Flashcard: What is a queue?"))
        #expect(list.components(separatedBy: "Flashcard: ").count + list.components(separatedBy: "Topic: ").count - 2 <= KnowledgeSearch.most)
        // About 2,500 tokens at most.
        #expect(list.count < 10_000)

        // The time that this thread has worked, as by the clock it takes longer while other tests run.
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let search = KnowledgeSearch(topics: store.library.topics, cards: store.decks.flatMap(\.cards))
        let found = search.shortlist(for: (0..<15).map { ["step \($0) of \(subjects[$0 % 8])", "rule"] })
        let seconds = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9
        #expect(!found.isEmpty && seconds < 1, "\(seconds) seconds")
    }

    /// The same idea in other words, with names of the kind that Gemini gives.
    @Test func theSearchFindsAnIdeaByItsOtherNames() {
        let filler = ["paging", "routing", "parsing", "caching", "locking", "indexing", "lexing", "linking"].flatMap { word in (1...10).map { Topic(name: "\(word) in \($0) steps") } }
        let topics = ["what big O means", "adjacency lists", "modulo operator", "integer overflow", "mutual exclusion", "conditional probability", "recursion", "hash functions"].map { Topic(name: $0) }
        let search = KnowledgeSearch(topics: filler + topics, cards: [])
        for (names, index) in [
            (["time complexity", "big-O notation"], 0), (["storing a graph in memory", "adjacency list"], 1), (["remainder after division", "%", "modulo"], 2),
            (["numbers too large for 32 bits", "overflow"], 3), (["locks for threads", "mutex", "mutual exclusion"], 4), (["P(A | B)", "conditional probabilities"], 5),
            (["a function that calls itself", "recursive function", "recursion"], 6), (["hashing a key", "hash function"], 7)
        ] {
            let found = search.shortlist(for: [names]).map(\.prerequisite)
            #expect(found.contains(.topic(topics[index].id)) && found.count <= KnowledgeSearch.perThing, "\(names)")
        }
        #expect(search.shortlist(for: [["photosynthesis"]]).isEmpty)
    }

    /// By its title and its question alike, before one that only has the words somewhere on it.
    @Test func aCardIsFoundByItsTitleAndItsQuestion() throws {
        let filler = ["paging", "routing", "parsing", "caching", "locking", "lexing", "linking"].flatMap { word in (1...10).map { Topic(name: "\(word) in \($0) steps") } }
        var named = Card(name: "B-tree vs hash index", question: "Which one would you pick to find every order from last week?", answer: "The sorted one", dueOn: .now)
        let mention = Card(question: "What is a trade-off?", answer: "A choice, such as a B-tree or a hash index for all the orders of a week", dueOn: .now)
        func found(_ names: [String]) -> [KnowledgeSearch.Item] { KnowledgeSearch(topics: filler, cards: [mention, named]).shortlist(for: [names]) }
        #expect(found(["hash index"]).first?.prerequisite == .card(named.id) && found(["orders from last week"]).first?.prerequisite == .card(named.id))
        #expect(found(["hash index"]).first?.text == "B-tree vs hash index: Which one would you pick to find every order from last week? → The sorted one")
        named.name = nil
        #expect(!found(["hash index"]).map(\.prerequisite).contains(.card(named.id)) && found(["orders from last week"]).first?.prerequisite == .card(named.id))
    }

    @Test func aCardWithoutATitleGetsOne() async throws {
        let server = FakeGemini(.says("One."), .says("Two.")), kit = try TutorKit(server, store: store)
        let answer = FakeGemini.Reply.says(#"{"title": "Cost of BFS", "prerequisites": []}"#)
        server.addForm(answer)
        kit.tutor.follow(cards[0])
        await kit.ask("Why?")
        #expect(store.card(cards[0])?.name == "Cost of BFS" && server.formRequests[0].said.joined().contains(LibraryTools.titleGuide))
        #expect(kit.tutor.title(of: kit.tutor.conversation.chat) == "Cost of BFS" && server.requests[0].said[0].contains(#"Its title is "Cost of BFS"."#))
        // The tutor hears of a new one, once.
        store.setNames([cards[0]: "How fast BFS is"])
        await kit.ask("And?")
        #expect(server.requests[1].said.dropFirst(2).first?.contains(#"Its title is "How fast BFS is"."#) == true && server.requests[1].said.count == 4)
        // The learner's own stays, and one that's too long isn't used.
        server.addForm(answer)
        try await kit.tutor.prerequisites.find(cards[0])
        #expect(store.card(cards[0])?.name == "How fast BFS is")
        server.addForm(.says(MemoryTools.json(["title": .string(String(repeating: "a", count: 61)), "prerequisites": []])))
        try await kit.tutor.prerequisites.find(cards[1])
        #expect(store.card(cards[1])?.name == nil && store.card(cards[1])?.prerequisites == [])
    }

    @Test func itsOnlyDoneOnceAtATimeAndKeepsWhatTheLearnerAdds() async throws {
        let server = FakeGemini(), kit = try TutorKit(server, store: store), finder = kit.tutor.prerequisites
        server.addForm(Self.needs([("big O", [])], pause: .milliseconds(60)))
        server.addForm(Self.matches())
        #expect(finder.isNeeded(cards[0]))
        finder.start(cards[0])
        finder.start(cards[0])
        async let one: Void = finder.find(cards[0])
        async let two: Void = finder.find(cards[0])
        try await Task.sleep(for: .milliseconds(100))
        #expect(finder.states[cards[0]] == .working)
        store.setPrerequisites([.topic(store.topic(named: "queues").id)], of: cards[0])
        _ = try await (one, two)
        #expect(server.formRequests.count == 2 && names(cards[0]) == ["big O", "queues"] && !finder.isNeeded(cards[0]))

        // Done again, it only has what's needed now.
        server.addForm(Self.needs([("what n means", [])]))
        server.addForm(Self.matches())
        try await finder.find(cards[0])
        #expect(names(cards[0]) == ["what n means"])
        // A card that needs nothing doesn't have to be looked up.
        server.addForm(Self.needs([]))
        try await finder.find(cards[1])
        #expect(store.card(cards[1])?.prerequisites == [] && server.formRequests.count == 5)
    }

    @Test func whatGoesWrongIsSaidAndCanBeTriedAgain() async throws {
        let server = FakeGemini(), kit = try TutorKit(server, store: store), finder = kit.tutor.prerequisites
        for (reply, message) in [(FakeGemini.Reply.failing(429, "Quota"), "limit"), (.says("{\"prereq"), "cut off"), (.says("[]"), "cut off")] {
            server.addForm(reply)
            await #expect(throws: (any Error).self) { try await finder.find(cards[0]) }
            guard case .failed(let text) = finder.states[cards[0]] else { Issue.record("It didn't fail"); continue }
            #expect(text.contains(message) && store.card(cards[0])?.prerequisites == nil)
        }
        // Nothing is asked once the month's limit has been reached.
        kit.settings.set(1.0, forKey: TutorSpending.limitKey)
        kit.tutor.spending.add(1, on: kit.clock.now)
        await #expect(throws: (any Error).self) { try await finder.find(cards[0]) }
        #expect(server.formRequests.count == 3)
        kit.settings.set(0.0, forKey: TutorSpending.limitKey)
        server.addForm(Self.needs([("big O", [])]))
        server.addForm(Self.matches())
        try await finder.find(cards[0])
        #expect(names(cards[0]) == ["big O"] && finder.states.isEmpty)
        // Nor without a key, or for a blank card.
        let blank = try #require(store.addBlankCard(toDeck: deck.id))
        #expect(finder.isNeeded(cards[1]) && !finder.isNeeded(blank))
        try kit.key.remove()
        #expect(!finder.isNeeded(cards[1]))
    }

    // MARK: The tutor

    @Test func theTutorHasThemWorkedOutBeforeItAnswers() async throws {
        let server = FakeGemini(.says("Do you know what $O$ means?"), .says("Right.")), kit = try TutorKit(server, store: store)
        server.addForm(Self.needs([("big O", [])]))
        server.addForm(Self.matches())
        kit.tutor.follow(cards[0])
        await kit.ask("Why O(n + m)?")
        #expect(kit.answers == ["Do you know what $O$ means?"] && names(cards[0]) == ["big O"])
        let opening = try #require(server.requests.first?.said)
        #expect(opening.count == 2 && opening[0].contains(#""topic":"big O""#) && !opening[0].contains("haven't been worked out") && opening[1] == "Why O(n + m)?")
        // This chat caused it, so it's in what the chat cost.
        #expect(abs(kit.tutor.conversation.chat.cost - 3 * TutorModel.helium.cost(of: .init(input: 1000, output: 100, thought: 100), on: kit.clock.now)) < 1e-9)
        await kit.ask("An upper bound")
        #expect(server.formRequests.count == 2 && server.requests.last?.said == opening + ["An upper bound"])
    }

    @Test func aChatThatStartedWithoutThemGetsThemLater() async throws {
        let server = FakeGemini(.says("One."), .says("Two."), .says("Three.")), kit = try TutorKit(server, store: store)
        kit.tutor.follow(cards[0])
        // Gemini was busy, so the tutor was asked to do it, and it didn't.
        await kit.ask("Why?")
        #expect(server.requests[0].said[0].contains("haven't been worked out yet") && kit.answers == ["One."])
        server.addForm(Self.needs([("big O", [])]))
        server.addForm(Self.matches())
        await kit.ask("And then?")
        let said = server.requests[1].said
        #expect(said.count == 4 && said[2].contains("What they should know before this card") && said[2].contains("big O") && said[3] == "And then?")
        await kit.ask("So?")
        #expect(server.requests[2].said == said + ["So?"])
    }

    @Test func stoppingWhileTheyAreWorkedOutSendsNothing() async throws {
        let server = FakeGemini(.says("One.")), kit = try TutorKit(server, store: store)
        server.addForm(Self.needs([("big O", [])], pause: .milliseconds(40)))
        server.addForm(Self.matches())
        kit.tutor.follow(cards[0])
        kit.tutor.conversation.draft = "Why?"
        kit.tutor.conversation.send(hasSeenAnswer: false)
        for _ in 0..<100 where kit.tutor.conversation.activity == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(kit.tutor.conversation.activity == "Working out what to know first")
        kit.tutor.conversation.stop()
        // It's kept for the next time all the same.
        for _ in 0..<100 where store.card(cards[0])?.prerequisites == nil { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(names(cards[0]) == ["big O"] && server.requests.isEmpty && !kit.tutor.conversation.isAnswering)
    }

    // MARK: Pictures

    /// What's in the panel, as pictures leave out anything on its glass.
    @Test(arguments: [ColorScheme.light, .dark]) func theListInItsColours(scheme: ColorScheme) async throws {
        let server = FakeGemini(), kit = try TutorKit(server, store: store)
        let styles = [CardStyle(), CardStyle(card: RGB(0x3B524C), font: RGB(0xC9BFB0))]
        func draw(_ name: String, _ id: Card.ID, _ style: CardStyle = CardStyle()) async throws -> Int {
            let palette = StudyPalette(card: CardPalette(style, scheme, isPlain: true))
            let view = PrerequisiteList(id: id, look: .init(palette)).padding(16).frame(maxHeight: .infinity, alignment: .top).background(palette.card.background)
            return try await Snapshot.draw(view.environment(store).environment(\.tutor, kit.tutor), CGSize(width: 320, height: 480), scheme, name: name).colors
        }
        server.addForm(Self.needs([("x", [])], pause: .seconds(1)))
        // Only a line of text, so there's little to count.
        _ = try await draw("info-working", cards[1])
        let topics = ["what big O means", "adjacency lists", "what n means in a graph", "what m means in a graph"].map { store.topic(named: $0) }
        store.record(.right, for: topics[0].id)
        store.setKnown(false, topic: topics[1].id)
        store.setPrerequisites([.card(cards[1])] + topics.map { .topic($0.id) }, of: cards[0])
        for (index, style) in styles.enumerated() { #expect(try await draw("info-\(index)", cards[0], style) > 4) }
        try kit.key.remove()
        let new = store.addCards([CardText(front: [Block(.title, "What is a tree?")], back: [Block(.title, "Connected, no cycles")])], toDeck: deck.id)[0]
        #expect(try await draw("info-nokey", new) > 1)
    }
}

/// With the other tests that click for real.
extension TypingTests {
    @Test func theInfoButtonOpensThePrerequisites() async throws {
        defer { window.close() }
        let store = LibraryStore(fileURL: nil), deck = store.createDeck("Graphs").id
        let cards = store.addCards(["How long does BFS take?", "What is a tree?"].map { CardText(front: [Block(.title, $0)], back: [Block(.title, "A")]) }, toDeck: deck)
        let server = FakeGemini(), kit = try TutorKit(server, store: store)
        server.addForm(PrerequisiteTests.needs([("what a graph is", [])], pause: .milliseconds(60)))
        server.addForm(PrerequisiteTests.matches())
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        // It only shows under the pointer, which a test can't move here. VoiceOver opens the same panel from the row.
        #expect(screen.find("Show prerequisites") == nil)
        #expect(await screen.becomes { actions(named: "Show prerequisites", in: screen).count == 2 })
        _ = actions(named: "Show prerequisites", in: screen).last?.handler?()
        // It starts at once, and the card on the stage stays.
        #expect(await screen.becomes { screen.find("Close prerequisites") != nil && screen.find("Working out what to know first…") != nil })
        #expect(await screen.becomes { screen.find("Not in your memory bank") != nil && screen.find("What a graph is, Not tested yet") != nil })
        #expect(store.card(cards[1])?.prerequisites?.count == 1 && screen.session.activeID == cards[0])
        _ = try Snapshot.draw(screen.window, name: "info-study")

        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.find("Close prerequisites") == nil } && !screen.hasLeft)
        // A second click on the button closes it too, as does one anywhere else.
        for isButton in [true, false] {
            _ = actions(named: "Show prerequisites", in: screen).last?.handler?()
            #expect(await screen.becomes { screen.find("Close prerequisites") != nil })
            try await screen.settle(300)
            // It stays in the row while the panel is up.
            if isButton { try await screen.click("Hide prerequisites") } else { try await screen.click(at: CGPoint(x: 1200, y: 860)) }
            #expect(await screen.becomes { screen.find("Close prerequisites") == nil })
        }
        #expect(server.formRequests.count == 2)
    }
    private func actions(named name: String, in screen: StudyScreen) -> [NSAccessibilityCustomAction] {
        func search(_ element: Any) -> [NSAccessibilityCustomAction] {
            guard let element = element as? NSObject else { return [] }
            func value(_ key: String) -> [Any] { element.responds(to: Selector(key)) ? element.value(forKey: key) as? [Any] ?? [] : [] }
            return value("accessibilityCustomActions").compactMap { $0 as? NSAccessibilityCustomAction }.filter { $0.name == name } + value("accessibilityChildren").flatMap(search)
        }
        return screen.window.contentView.map(search) ?? []
    }
}
