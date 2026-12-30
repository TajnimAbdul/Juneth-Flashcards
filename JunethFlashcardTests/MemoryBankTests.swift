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

    /// A card that's forgotten comes back until it's rated better, which mustn't settle the doubt at once.
    @Test func rememberingACardAgainInTheSameSessionSettlesNothing() {
        let topic = store.topic(named: "queues")
        store.setPrerequisites([.topic(topic.id)], of: cards[0])
        let other = store.topic(named: "stacks")
        store.setPrerequisites([.topic(other.id)], of: cards[1])
        store.record(.right, for: topic.id)
        store.record(.right, for: other.id)
        learn(cards[0])
        store.recordReview(of: cards[0], rating: .again, comesBack: true)
        pass(days: 0.001)
        store.recordReview(of: cards[0], rating: .good, comesBack: false)
        #expect(standing(topic.id) == Standing(isKnown: false, reason: .doubt("How long does BFS take?")))
        // On a later day, it does.
        pass(days: 1)
        #expect(!standing(topic.id).isKnown)
        store.recordReview(of: cards[0], rating: .good, comesBack: false)
        #expect(standing(topic.id).isKnown)
        // A new card that's still being learned hasn't been forgotten.
        store.recordReview(of: cards[1], rating: .again, comesBack: true)
        #expect(standing(other.id).isKnown)
    }

    /// No topic is left alone for longer than a card, as there are exams.
    @Test func aTopicIsAskedAboutAgainWithin60Days() throws {
        let topic = store.topic(named: "big O"), tools = MemoryTools(store: store)
        func answer(_ result: Value) -> String { tools.run(ToolCall(tool: "record_topic_result", arguments: ["topic_id": .string(topic.id.uuidString), "result": result, "question": "What does it say?"])).text }
        #expect(answer("right").contains(#""ask_again_in_days":38"#))
        pass(days: 30)
        #expect(answer("right").contains(#""ask_again_in_days":60"#) && FSRS.interval(for: store.topic(topic.id)!.memory!, target: 0.8) > 60)
        pass(days: 60)
        #expect(standing(topic.id).isKnown)
        pass(days: 1)
        #expect(!standing(topic.id).isKnown && (standing(topic.id).chance ?? 0) > 0.8)
        // What it's told doesn't contradict itself.
        #expect(answer("wrong").contains(#""ask_again_in_days":0"#))
        let right = answer("right")
        #expect(!right.contains(#""ask_again_in_days":0"#) && right.contains("leave it for the rest of this chat"))
    }

    @Test func anAnswerJustAfterAnExplanationSaysLittle() {
        let topic = store.topic(named: "Bellman-Ford"), told = store.topic(named: "heaps"), known = store.topic(named: "queues"), wrong = store.topic(named: "stacks")
        store.record(.right, for: known.id)
        pass(days: 7)
        store.noteGap(in: topic.id)
        store.noteGap(in: known.id)
        store.setKnown(false, topic: told.id)
        store.record(.wrong, for: wrong.id)
        let before = store.topic(known.id)?.memory
        pass(days: 0.01)
        for id in [topic.id, told.id, known.id, wrong.id] { store.record(.right, for: id) }
        // It's settled for now, but no longer than after a wrong answer.
        #expect(standing(topic.id).isKnown && standing(told.id).isKnown && store.topic(topic.id)?.wait == store.topic(wrong.id)?.wait)
        #expect(store.topic(topic.id)!.wait <= 2 && store.topic(told.id)?.wait == store.topic(topic.id)?.wait)
        // One that was known before stays as it was, and doesn't gain from it.
        #expect(store.topic(known.id)?.memory == before)
        // Taking in another topic works it out the same way.
        let memory = store.topic(topic.id)?.memory
        store.merge(topic.id, store.topic(named: "shortest paths").id)
        #expect(store.topic(topic.id)?.memory == memory && store.topic(topic.id)?.results.map(\.isTaught) == [true])
        // On another day, it counts as any other.
        store.noteGap(in: topic.id)
        pass(days: 7)
        store.record(.right, for: topic.id)
        #expect(store.topic(topic.id)?.results.last?.isTaught == nil && store.topic(topic.id)?.memory != memory && store.topic(topic.id)!.wait > 2)
    }

    @Test func whatTheLearnerSaysTheyKnowFades() {
        let topic = store.topic(named: "queues")
        store.setPrerequisites([.topic(topic.id)], of: cards[0])
        store.setKnown(true, topic: topic.id)
        let day = clock.now
        pass(days: 30)
        #expect(standing(topic.id) == Standing(isKnown: true, reason: .said(day, isKnown: true)))
        pass(days: 15)
        #expect(standing(topic.id) == Standing(isKnown: false, reason: .said(day, isKnown: true)) && standing(topic.id).text.hasPrefix("You said you knew it"))
        // A card that needs it can show it instead.
        learn(cards[0])
        #expect(standing(topic.id).reason == .implied(by: ["How long does BFS take?"]))
        // That they don't know it doesn't fade.
        store.setKnown(false, topic: topic.id)
        pass(days: 100)
        #expect(standing(topic.id).text.hasPrefix("You said you don't know it"))
    }

    @Test func aTopicIsFoundByAnotherNameButNotByAVagueOne() {
        let topic = store.topic(named: "updating distances through neighbours", or: ["edge relaxation", "network", "du/dx", "relaxing an edge"])
        #expect(store.topic(named: "Edge relaxation").id == topic.id && store.topic(named: "What relaxing an edge means").id == topic.id)
        #expect(store.topic(named: "network").id != topic.id && store.topic(named: "du/dx").id != topic.id)
        // The start of a word is enough to search by.
        let tools = MemoryTools(store: store), found = tools.run(ToolCall(tool: "search_topics", arguments: ["text": "relax"])).text
        #expect(found.contains("updating distances through neighbours") && found.contains(#""other_names":["edge relaxation""#))
        #expect(store.topics(like: "rel").isEmpty && store.topics(like: "relaxed").map(\.id) == [topic.id])
    }

    @Test func theTutorOffersACardForAGapThatNothingNeeds() {
        let tools = MemoryTools(store: store), topic = store.topic(named: "queues")
        store.setPrerequisites([.topic(topic.id)], of: cards[0])
        let lone = store.topic(named: "stacks")
        func note(_ id: Topic.ID) -> String { tools.run(ToolCall(tool: "note_gap", arguments: ["topic_id": .string(id.uuidString)])).text }
        #expect(note(lone.id).contains("offer in one short sentence to make a card") && !note(topic.id).contains("offer"))
        store.give(lone.id, card: cards[1])
        #expect(!note(lone.id).contains("offer"))
    }

    @Test func aCardMadeForATopicTakesOverAtItsFirstRating() {
        let topic = store.topic(named: "queues"), untested = store.topic(named: "stacks")
        store.record(.right, for: topic.id)
        store.give(topic.id, card: cards[1])
        store.give(untested.id, card: cards[0])
        // Nothing is known about the new card yet, but there is about the topic.
        #expect(standing(topic.id).isKnown && standing(untested.id) == Standing(isKnown: false, reason: .newCard))
        #expect([topic, untested].map { store.memoryBank.place(of: .topic($0.id)) } == [.card, .card])
        // It's the same for something that needs the card itself.
        #expect(store.memoryBank.standing(of: .card(cards[1])) == standing(topic.id) && store.memoryBank.place(of: .card(cards[1])) == .card)
        #expect(store.memoryBank.standing(of: .card(cards[0]))?.reason == .newCard)
        store.recordReview(of: cards[1], rating: .again, comesBack: true)
        #expect(!standing(topic.id).isKnown)
        if case .card = standing(topic.id).reason {} else { Issue.record("The card hasn't taken over") }
        // It says which card, so that a wrong one can be seen.
        #expect(standing(topic.id).text.hasSuffix("on “How long does DFS take?”"))
        pass(days: 4)
        store.recordReview(of: cards[1], rating: .good, comesBack: false)
        learn(cards[1])
        #expect(standing(topic.id).isKnown && store.topic(topic.id)?.results.count == 1)
        // Without the card, the old results count again.
        store.deleteCard(cards[1])
        if case .tested = standing(topic.id).reason {} else { Issue.record("The results are gone") }
    }

    @Test func aQuestionThatShowsAGapCountsForLessThanAWrongAnswer() {
        let topic = store.topic(named: "queues")
        store.setPrerequisites([.topic(topic.id)], of: cards[0])
        store.record(.right, for: topic.id)
        pass(days: 7)
        let before = store.topic(topic.id)
        store.noteGap(in: topic.id)
        #expect(standing(topic.id) == Standing(isKnown: false, reason: .asked(clock.now)) && store.memoryBank.place(of: .topic(topic.id)) == .inBank)
        // What's remembered of it is the same, so one right answer settles it.
        #expect(store.topic(topic.id)?.memory == before?.memory && store.topic(topic.id)?.results == before?.results)
        pass(days: 0.01)
        store.record(.right, for: topic.id)
        #expect(standing(topic.id).isKnown)
        // So does the learner's word, or a card that needs it.
        store.noteGap(in: topic.id)
        pass(days: 0.01)
        store.setKnown(true, topic: topic.id)
        #expect(standing(topic.id).isKnown)
        store.noteGap(in: topic.id)
        #expect(!standing(topic.id).isKnown)
        pass(days: 1)
        learn(cards[0])
        #expect(standing(topic.id).isKnown)
        // It's kept, even if nothing needs it.
        let other = store.topic(named: "stacks")
        store.noteGap(in: other.id)
        store.setPrerequisites([], of: cards[0])
        #expect(store.topic(other.id) != nil)
    }

    @Test func twoTopicsBecomeOneWithTheResultsOfBoth() throws {
        let one = store.topic(named: "big O", or: ["order"]), two = store.topic(named: "asymptotic upper bounds", or: ["order", "Landau symbol"])
        store.record(.wrong, for: one.id)
        pass(days: 1)
        store.record(.right, for: two.id)
        store.setKnown(false, topic: one.id)
        pass(days: 7)
        store.record(.right, for: two.id)
        store.setPrerequisites([.topic(one.id), .topic(two.id), .card(cards[1])], of: cards[0])
        store.setPrerequisites([.topic(one.id)], of: cards[1])
        store.deleteCard(cards[1])
        store.merge(one.id, two.id)

        let kept = try #require(store.topic(two.id))
        #expect(store.library.topics.count == 1 && kept.otherNames == ["order", "Landau symbol", "big O"] && kept.statement?.isKnown == false)
        // As if they had been one from the start.
        var whole = Topic(name: "x")
        for result in [store.library.topics[0].results[0], kept.results[1], kept.results[2]] { whole.record(result.grade, on: result.date) }
        #expect(kept.results.map(\.grade) == [.wrong, .right, .right] && kept.memory == whole.memory && kept.results == whole.results)
        #expect(store.card(cards[0])?.prerequisites == [.topic(two.id), .card(cards[1])])
        // Also in the bin, and for a chat that knows the old one.
        store.restore(try #require(store.binnedItems.first).id)
        #expect(store.card(cards[1])?.prerequisites == [.topic(two.id)] && store.topic(one.id)?.id == two.id)
        #expect(MemoryTools(store: store).run(ToolCall(tool: "record_topic_result", arguments: ["topic_id": .string(one.id.uuidString), "result": "right", "question": "What is it?"])).isError == false)
        #expect(store.topic(two.id)?.results.count == 4)
        store.merge(one.id, two.id)
        #expect(store.library.topics.count == 1)
    }

    @Test func topicsWithACardEachStayApart() {
        let (one, two, three) = (store.topic(named: "a queue"), store.topic(named: "FIFO"), store.topic(named: "first come"))
        store.give(one.id, card: cards[0])
        store.give(two.id, card: cards[1])
        store.merge(one.id, two.id)
        #expect(store.library.topics.count == 3)
        // The one with a card stays, whatever is known about the other.
        store.record(.right, for: three.id)
        store.merge(three.id, two.id)
        #expect(store.library.topics.map(\.id) == [one.id, two.id] && store.topic(two.id)?.cardID == cards[1] && store.topic(two.id)?.results.count == 1)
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
        server.add(.calls(("record_topic_result", json(["topic_id": .string(topic.id.uuidString), "result": "right", "question": "What does O(n) mean?"]))))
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

    /// "+ C" at the end of a wrong integral used to count as knowing about the constant.
    @Test func onlyWhatWasAskedCountsAsKnown() async throws {
        let topic = store.topic(named: "constant of integration"), tools = MemoryTools(store: store)
        func call(_ result: Value, _ question: Value? = nil) -> ToolCall {
            var arguments: [String: Value] = ["topic_id": .string(topic.id.uuidString), "result": result]
            arguments["question"] = question
            return ToolCall(tool: "record_topic_result", arguments: arguments)
        }
        for result in ["right", "partly"] as [Value] {
            #expect(tools.run(call(result)).isError && tools.run(call(result, " ")).isError)
        }
        #expect(store.topic(topic.id)?.results.isEmpty == true)
        // A mistake shows by itself.
        #expect(!tools.run(call("wrong")).isError && !tools.run(call("right", "Why is there a C?")).isError)
        #expect(store.topic(topic.id)?.results.map(\.grade) == [.wrong, .right])

        // In the first answer of a chat, it can't have asked anything, whatever it says.
        let other = store.topic(named: "range"), server = FakeGemini(), kit = try TutorKit(server, store: store)
        func record(_ result: Value) -> FakeGemini.Reply {
            .calls(("record_topic_result", json(["topic_id": .string(other.id.uuidString), "result": result, "question": "What does it print?"])))
        }
        for reply in [record("right"), .says("No. What does range(3) give?"), record("right"), .says("Correct")] { server.add(reply) }
        kit.tutor.follow(nil)
        await kit.ask("It prints [0, 1, 2], right?")
        #expect(server.requests[1].results.last?.isError == true && store.topic(other.id)?.results.isEmpty == true)
        await kit.ask("0, 1 and 2")
        #expect(server.requests[3].results.last?.isError == false && store.topic(other.id)?.results.map(\.grade) == [.right])
    }

    @Test func oneSearchTakesSeveralWords() throws {
        for name in ["chain rule", "product rule", "sine and cosine"] { _ = store.topic(named: name) }
        for number in 1...20 { _ = store.topic(named: "graph number\(number)") }
        func search(_ arguments: [String: Value]) throws -> [String: Value] {
            try #require(try JSONDecoder().decode(Value.self, from: Data(MemoryTools(store: store).run(ToolCall(tool: "search_topics", arguments: arguments)).text.utf8)).objectValue)
        }
        func names(_ found: [String: Value]) -> [String] { (found["topics"]?.arrayValue ?? []).compactMap { $0.objectValue?["topic"]?.stringValue } }
        let found = try search(["texts": ["graph", "chain rule", "product rule", "taylor"]])
        // One with many doesn't push out the rest, and none is there twice.
        #expect(names(found).count { $0.hasPrefix("graph") } == 8 && names(found).contains("chain rule") && names(found).count { $0 == "product rule" } == 1)
        #expect(found["nothing_like"] == ["taylor"] && found["total"] == 22)
        // As it was asked before.
        #expect(try names(search(["text": "sine"])) == ["sine and cosine"])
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

    @Test func theTutorNotesAGapOnceItHasSeenWhatsLikeIt() async throws {
        let known = store.topic(named: "hash functions"), clock = clock, server = FakeGemini(), kit = try TutorKit(server, store: store)
        kit.clock.now = clock.now
        store.setPrerequisites([.topic(known.id)], of: cards[0])
        func note(_ fields: [String: Value]) -> (String, String) { ("note_gap", json(.object(fields.merging(["needed_for_card": .string(cards[0].uuidString)]) { $1 }))) }
        #expect(TutorRules.instructions("").contains("call note_gap"))
        server.add(.calls(note(["topic": "how a hash index stores keys", "other_names": ["hash function buckets"]])))
        server.add(.calls(note(["topic": "how a hash index stores keys", "is_new": true])))
        // One that's there already isn't new, whatever it says.
        server.add(.calls(note(["topic": "a hash function", "is_new": true])))
        server.add(.calls(note(["topic": "leaf pages", "is_new": true])))
        server.add(.calls(note(["topic": "disk seeks", "is_new": true])))
        server.add(.says("It scatters them."))
        kit.tutor.follow(cards[0])
        await kit.ask("Why can't a hash index do this?")
        let results = server.requests.last?.results.map(\.text) ?? []
        try #require(results.count == 5)
        #expect(results[0].contains(#""noted":false"#) && results[0].contains("hash functions") && results[1].contains(#""is_new":true"#))
        #expect(results[2].contains(known.id.uuidString) && results[2].contains(#""is_new":false"#) && results[4].contains("the most"))
        #expect(store.library.topics.map(\.name) == ["hash functions", "how a hash index stores keys", "leaf pages"])
        #expect(store.library.topics.allSatisfy { !standing($0.id).isKnown && $0.askedOn != nil })
        #expect(store.card(cards[0])?.prerequisites == store.library.topics.map { .topic($0.id) })

        // The next question can add two more.
        server.add(.calls(note(["topic": "disk seeks", "is_new": true])))
        server.add(.says("Like this."))
        await kit.ask("And on disk?")
        #expect(store.library.topics.count == 4)
    }

    @Test func aGapThatACardCoversIsLeftToTheCard() throws {
        let tools = MemoryTools(store: store), topic = store.topic(named: "queues")
        func note(_ arguments: [String: Value]) -> TutorTools.Result { tools.run(ToolCall(tool: "note_gap", arguments: arguments)) }
        // A flashcard that may teach it is shown first.
        #expect(note(["topic": "DFS"]).text.contains("How long does DFS take?") && store.library.topics.count == 1)
        store.give(topic.id, card: cards[1])
        store.recordReview(of: cards[1], rating: .good, comesBack: false)
        #expect(note(["topic_id": .string(topic.id.uuidString)]).text.contains("Nothing was noted") && store.topic(topic.id)?.askedOn == nil)
        // Without prerequisites, it says so, or they'd never be worked out.
        #expect(note(["topic": "stacks", "needed_for_card": .string(cards[0].uuidString)]).text.contains("haven't been worked out yet") && store.card(cards[0])?.prerequisites == nil)
        #expect(note([:]).isError && note(["topic_id": "x"]).isError && note(["topic": "y", "needed_for_card": .string(UUID().uuidString)]).isError)
        #expect(store.library.topics.count == 2)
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
