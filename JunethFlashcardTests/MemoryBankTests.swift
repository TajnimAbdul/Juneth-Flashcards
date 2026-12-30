import AppKit
import Foundation
import MCP
import SwiftUI
import Testing
@testable import JunethFlashcard

/// What the app thinks the learner knows.
@MainActor
final class MemoryBankTests {
    private final class Clock { var now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12))! }

    private let clock = Clock()
    private let store: LibraryStore
    private let deck: Deck
    /// "How long does BFS take?" and "How long does DFS take?"
    private let cards: [Card.ID]

    init() {
        let clock = clock
        store = LibraryStore(fileURL: nil, now: { clock.now })
        deck = store.createDeck("Graphs")
        cards = store.addCards(["BFS", "DFS"].map { CardText(front: [Block(.title, "How long does \($0) take?")], back: [Block(.title, "O(n + m)")]) }, toDeck: deck.id)
    }

    private func pass(days: Double) { clock.now += days * 86_400 }
    private func standing(_ topic: Topic.ID) -> Standing { store.memoryBank.standing(of: store.topic(topic)!) }

    /// Rates a card Good, a few days apart, until it's known.
    private func learn(_ id: Card.ID) {
        while store.card(id)?.isKnown == false {
            store.recordReview(of: id, rating: .good, comesBack: false)
            pass(days: 4)
        }
    }

    // MARK: Topics

    /// The numbers that `docs/ai.md` gives.
    @Test func aTopicFadesAsACardDoes() throws {
        func topic(_ grades: (Topic.Grade, after: Double)...) -> (week: Int, days: Int) {
            var topic = Topic(name: "x"), date = clock.now
            for (grade, days) in grades {
                date += days * 86_400
                topic.record(grade, on: date)
            }
            #expect(topic.recall(on: date) == nil)
            return (Int(((topic.recall(on: date + 7 * 86_400) ?? 0) * 100).rounded()), Int(FSRS.interval(for: topic.memory!, target: 0.8).rounded()))
        }
        #expect(topic((.right, 0)) == (89, 38))
        #expect(topic((.partly, 0)) == (81, 8))
        #expect(topic((.wrong, 0)) == (44, 0))
        #expect(topic((.wrong, 0), (.right, 0.01)) == (67, 1))
        #expect(topic((.wrong, 0), (.right, 0.01), (.right, 7)) == (84, 15))
    }

    @Test func aTopicIsOnlyKeptOnce() {
        let topic = store.topic(named: "big O")
        #expect(store.topic(named: "Big-O notation").id == topic.id && store.topic(named: " what big O means ").id == topic.id)
        #expect(store.topic(named: "big Omega").id != topic.id)
        #expect(store.topic(named: "what n means in a graph").id != store.topic(named: "what m means in a graph").id)
        #expect(store.topics(like: "O notation").map(\.name) == ["big O"])
        #expect(store.topics(like: "").count == 4)
    }

    // MARK: What's known

    @Test func aTopicIsTestedAndTestedAgainOnceItFades() {
        let topic = store.topic(named: "adjacency lists")
        #expect(standing(topic.id) == Standing(isKnown: false, reason: .never))
        let first = store.record(.right, for: topic.id)?.results.last
        #expect(first?.expected == nil && first?.isAsGood == true && standing(topic.id).isKnown)
        pass(days: 7)
        // Every day a little less.
        let week = standing(topic.id).chance ?? 0
        pass(days: 14)
        #expect(standing(topic.id).isKnown && (standing(topic.id).chance ?? 1) < week && week < 1)
        pass(days: 20)
        #expect(!standing(topic.id).isKnown)
        let again = store.record(.right, for: topic.id)?.results.last
        #expect((again?.expected ?? 1) < 0.8 && again?.isAsGood == true)
        pass(days: 60)
        #expect(standing(topic.id).isKnown)
        #expect(store.record(.wrong, for: topic.id)?.results.last?.isAsGood == false && !standing(topic.id).isKnown)
        #expect(store.topic(topic.id)?.results.map(\.grade) == [.right, .right, .wrong])
    }

    @Test func aKnownCardImpliesWhatItNeeds() {
        let topic = store.topic(named: "proof by contradiction")
        store.setPrerequisites([.topic(topic.id)], of: cards[0])
        store.setPrerequisites([.topic(topic.id), .card(cards[0]), .card(cards[1])], of: cards[1])
        // A card can't need itself.
        #expect(store.card(cards[1])?.prerequisites == [.topic(topic.id), .card(cards[0])])
        #expect(!standing(topic.id).isKnown)
        store.recordReview(of: cards[0], rating: .good, comesBack: false)
        // At 32% it isn't known well enough yet.
        #expect(store.card(cards[0])?.isKnown == (store.card(cards[0])!.mastery.progress >= 0.48))
        learn(cards[0])
        #expect(standing(topic.id) == Standing(isKnown: true, reason: .implied(by: ["How long does BFS take?"])))

        // Unless the learner says otherwise.
        store.setKnown(false, topic: topic.id)
        #expect(!standing(topic.id).isKnown)
        store.setKnown(true, topic: topic.id)
        #expect(standing(topic.id).isKnown)
        // A test says more than that.
        pass(days: 1)
        store.record(.wrong, for: topic.id)
        #expect(!standing(topic.id).isKnown)
    }

    @Test func forgettingACardCastsDoubtOnWhatItNeeds() {
        let topic = store.topic(named: "queues")
        store.setPrerequisites([.topic(topic.id)], of: cards[0])
        store.setPrerequisites([.topic(topic.id)], of: cards[1])
        learn(cards[0])
        learn(cards[1])
        #expect(standing(topic.id).isKnown)
        store.recordReview(of: cards[0], rating: .again, comesBack: true)
        #expect(standing(topic.id) == Standing(isKnown: false, reason: .doubt("How long does BFS take?")))
        // The card may have been forgotten for another reason, which a question settles.
        pass(days: 0.01)
        store.record(.right, for: topic.id)
        #expect(standing(topic.id).isKnown)
    }

    @Test func aCardMadeForATopicTakesOver() {
        let topic = store.topic(named: "queues")
        store.record(.right, for: topic.id)
        store.give(topic.id, card: cards[1])
        #expect(standing(topic.id) == Standing(isKnown: false, reason: .newCard))
        learn(cards[1])
        #expect(standing(topic.id).isKnown && store.topic(topic.id)?.results.count == 1)
        // Without the card, the old results count again.
        store.deleteCard(cards[1])
        if case .tested = standing(topic.id).reason {} else { Issue.record("The results are gone") }
    }

    @Test func aTopicThatNothingNeedsIsLetGo() {
        let (used, tested, spare) = (store.topic(named: "queues"), store.topic(named: "stacks"), store.topic(named: "heaps"))
        store.record(.right, for: tested.id)
        store.setPrerequisites([.topic(used.id), .topic(spare.id)], of: cards[0])
        store.setPrerequisites([.topic(used.id)], of: cards[0])
        #expect(store.topic(used.id) != nil && store.topic(tested.id) != nil && store.topic(spare.id) == nil)
        // It stays while a card that needs it can be restored.
        store.deleteCard(cards[0])
        store.setPrerequisites([], of: cards[1])
        #expect(store.topic(used.id) != nil)
    }

    @Test func itsAllSavedAndBackedUp() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), suite = UUID().uuidString, clock = clock
        defer {
            try? FileManager.default.removeItem(at: folder)
            UserDefaults().removePersistentDomain(forName: suite)
        }
        func open() -> LibraryStore { LibraryStore(fileURL: folder.appending(path: "library.json"), settings: UserDefaults(suiteName: suite)!, now: { clock.now }) }
        var store = open()
        let card = store.decks[0].cards[0].id, topic = store.topic(named: "queues")
        store.setPrerequisites([.topic(topic.id)], of: card)
        store.record(.partly, for: topic.id)
        let saved = store.library
        pass(days: 1)
        store = open()
        #expect(store.library == saved && store.topic(topic.id)?.memory != nil)
        store.record(.right, for: topic.id)
        store.setPrerequisites([], of: card)
        let backup = try #require(BackupStore(library: folder.appending(path: "library.json"), history: folder.appending(path: "history")).all.first)
        try store.restore(backup)
        #expect(store.card(card)?.prerequisites == [.topic(topic.id)] && store.topic(topic.id)?.results.count == 1)

        // A library from before there were any.
        var old = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: folder.appending(path: "library.json"))) as? [String: Any])
        old["topics"] = nil
        let library = try JSONDecoder().decode(Library.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(library.topics.isEmpty && library.decks.count == store.decks.count)
    }

    // MARK: The tutor

    private func json(_ value: Value) -> String { MemoryTools.json(value) }

    @Test func theTutorWorksOutPrerequisitesOnceAndTestsThem() async throws {
        let known = store.topic(named: "what n means in a graph")
        store.record(.right, for: known.id)
        let clock = clock, server = FakeGemini(), kit = try TutorKit(server, store: store)
        kit.clock.now = clock.now
        server.add(.calls(("set_prerequisites", json(["card_id": .string(cards[0].uuidString), "prerequisites": [["topic": "What n means in a graph"], ["topic": "big O"], ["card_id": .string(cards[1].uuidString)]]]))))
        server.add(.says("What does $O(n)$ mean?"))
        kit.tutor.follow(cards[0])
        await kit.ask("Why O(n + m)?")
        #expect(server.requests[0].said[0].contains("haven't been worked out yet"))
        #expect(server.requests[0].body.objectValue?["system_instruction"]?.stringValue?.contains("never work it out yourself") == true)
        let topic = try #require(store.library.topics.first { $0.name == "big O" })
        #expect(store.card(cards[0])?.prerequisites == [.topic(known.id), .topic(topic.id), .card(cards[1])])
        let reply = try #require(server.requests[1].results.first?.text)
        #expect(reply.contains(#""status":"known""#) && reply.contains(#""status":"test first""#) && !reply.contains("chance_percent"))

        // It says how the answer went, and the app what that means.
        server.add(.calls(("record_topic_result", json(["topic_id": .string(topic.id.uuidString), "result": "wrong"]))))
        server.add(.says("Not quite."))
        await kit.ask("The exact time")
        #expect(store.topic(topic.id)?.results.map(\.grade) == [.wrong])
        #expect(server.requests[3].results.last?.text.contains("ask about it again near the end") == true)
        server.add(.calls(("record_topic_result", json(["topic_id": .string(topic.id.uuidString), "result": "right"]))))
        server.add(.says("Correct"))
        clock.now += 15 * 60
        await kit.ask("An upper bound on growth")
        #expect(server.requests[5].results.last?.text.contains("as well as expected or better") == true)

        // A week later, the next chat starts from there, without working them out again.
        clock.now += 7 * 86_400
        kit.clock.now = clock.now
        server.add(.says("Hello again."))
        kit.tutor.follow(cards[0])
        await kit.ask("Why O(n + m)?")
        let opening = try #require(server.requests.last?.said.first)
        #expect(!opening.contains("haven't been worked out") && opening.contains(#""topic":"big O""#) && opening.contains(#""chance_percent":67"#))
        #expect(opening.contains(#"{"on":"2026-12-29","result":"wrong"},{"on":"2026-12-29","result":"right"}"#))
        // Only what this card needs is sent.
        _ = store.topic(named: "something else")
        #expect(!opening.contains("something else"))
    }

    @Test func theLearnersWordAndNewCardsAreRecorded() async throws {
        let topic = store.topic(named: "queues"), tools = MemoryTools(store: store), id: Value = .string(topic.id.uuidString)
        #expect(tools.run(ToolCall(tool: "set_topic_known", arguments: ["topic_id": id, "known": true])).isError == false && standing(topic.id).isKnown)
        #expect(tools.run(ToolCall(tool: "link_topic_to_card", arguments: ["topic_id": id, "card_id": .string(cards[1].uuidString)])).isError == false)
        #expect(store.topic(topic.id)?.cardID == cards[1])
        #expect(tools.run(ToolCall(tool: "search_topics", arguments: ["text": "Queue"])).text.contains("queues"))
        #expect(tools.run(ToolCall(tool: "read_prerequisites", arguments: ["card_id": .string(cards[0].uuidString)])).text.contains("haven't been worked out"))
        // A list with a mistake in it changes nothing.
        let count = store.library.topics.count
        for wrong in [["topic": ""], ["card_id": .string(UUID().uuidString)], ["topic_id": "x"]] as [Value] {
            let reply = tools.run(ToolCall(tool: "set_prerequisites", arguments: ["card_id": .string(cards[0].uuidString), "prerequisites": [["topic": "brand new"], wrong]]))
            #expect(reply.isError)
        }
        #expect(store.library.topics.count == count && store.card(cards[0])?.prerequisites == nil)
        #expect(tools.run(ToolCall(tool: "record_topic_result", arguments: ["topic_id": id, "result": "great"])).isError)
    }

    // MARK: Properties

    private func properties(_ scheme: ColorScheme) -> NSWindow {
        FontLibrary.registerBundledFonts()
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 480, height: 580), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: CardProperties(id: cards[0]).environment(store))
        window.orderBack(nil)
        return window
    }

    @Test(arguments: [ColorScheme.light, .dark]) func propertiesShowWhatACardNeeds(scheme: ColorScheme) async throws {
        var window = properties(scheme)
        try await Task.sleep(for: .milliseconds(400))
        #expect(window.control("The tutor works these out") != nil)
        #expect(try Snapshot.draw(window, name: "properties-empty-\(scheme == .dark ? "dark" : "light")").colors > 3)
        window.close()

        let topics = ["what n means in a graph", "big O", "visiting each node only once, with a queue of those still to visit", "adjacency lists", "sums of degrees"].map(store.topic(named:))
        store.record(.right, for: topics[0].id)
        store.record(.wrong, for: topics[1].id)
        store.setKnown(false, topic: topics[3].id)
        store.setPrerequisites(topics.map { .topic($0.id) } + [.card(cards[1])], of: cards[1])
        learn(cards[1])
        store.setPrerequisites(topics.map { .topic($0.id) } + [.card(cards[1])], of: cards[0])
        store.recordReview(of: cards[0], rating: .good, comesBack: false)
        window = properties(scheme)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(400))
        #expect(window.control("Big O, Known from") != nil && window.control("How long does DFS take?") != nil)
        #expect(window.control("You said you don't know it") != nil)
        #expect(try Snapshot.draw(window, name: "properties-\(scheme == .dark ? "dark" : "light")").colors > 4)
    }
}
