import Foundation
import MCP
import SwiftUI
import Testing
@testable import JunethFlashcard

/// Talks to the tutor, with a fake Gemini at the other end.
@MainActor
struct TutorChatTests {
    private func library() -> (LibraryStore, [Card]) {
        let store = LibraryStore(fileURL: nil), deck = store.createDeck("Graphs")
        let ids = store.addCards([
            CardText(front: [Block(.title, "How long does BFS take?")], back: [Block(.title, "O(n + m)")]),
            CardText(front: [Block(.title, "What is a tree?")], back: [Block(.title, "Connected, no cycles")])
        ], toDeck: deck.id)
        return (store, ids.compactMap(store.card))
    }

    // MARK: Gemini

    @Test func anAnswerIsPutTogetherFromItsPieces() async throws {
        let server = FakeGemini(.says("Think of ", "a **queue**.", usage: #""total_input_tokens":2000,"total_cached_tokens":500,"total_output_tokens":30,"total_thought_tokens":70,"total_tool_use_tokens":9"#))
        var text: [String] = [], turn: Gemini.Turn?
        for try await event in server.gemini.answer(.init(model: "gemini-helium", instructions: "Teach.", steps: [Gemini.input([Gemini.text("Hi")])]), key: "KEY") {
            switch event {
            case .text(let more): text.append(more)
            case .finished(let whole): turn = whole
            }
        }
        #expect(text == ["Think of ", "a **queue**."])
        #expect(turn?.usage == .init(input: 2000, cached: 500, toolUse: 9, output: 30, thought: 70))
        #expect(turn?.steps == [
            ["type": "thought", "signature": "SIGNED"],
            ["type": "model_output", "content": [["type": "text", "text": "Think of a **queue**."]]]
        ])
        let request = try #require(server.requests.first), body = try #require(request.body.objectValue)
        #expect(request.headers["x-goog-api-key"] == "KEY" && request.headers["Api-Revision"] == "2026-05-20")
        #expect(request.address.query() == "alt=sse" && !request.address.absoluteString.contains("KEY"))
        #expect(body["model"] == "gemini-helium" && body["store"] == false && body["stream"] == true && body["system_instruction"] == "Teach.")
    }

    @Test func aToolsInputIsPutTogetherToo() async throws {
        let server = FakeGemini(.calls(("read_card", #"{"card_id":"abc \"d\""}"#)))
        var turn: Gemini.Turn?
        for try await case .finished(let whole) in server.gemini.answer(.init(model: "m", instructions: "", steps: []), key: "KEY") { turn = whole }
        let call = try #require(turn?.steps.last?.objectValue)
        #expect(call["type"] == "function_call" && call["name"] == "read_card" && call["id"] == "call0")
        #expect(call["arguments"] == ["card_id": "abc \"d\""])
    }

    @Test(arguments: [
        (400, "API key not valid. Please pass a valid API key.", Gemini.Failure.keyRefused), (403, "Denied", .keyRefused), (404, "No such model", .modelGone),
        (429, "Quota", .limitReached), (503, "Overloaded", .busy), (400, "The key KEY is odd", .other("The key … is odd"))
    ]) func whatWentWrongIsSaidPlainly(status: Int, message: String, failure: Gemini.Failure) async {
        let server = FakeGemini(.failing(status, message))
        await #expect(throws: failure) {
            for try await _ in server.gemini.answer(.init(model: "m", instructions: "", steps: []), key: "KEY") {}
        }
    }

    @Test func anAnswerThatStopsHalfwayIsAFailure() async {
        let start = #"{"index":0,"step":{"type":"model_output"},"event_type":"step.start"}"#
        for (events, failure) in [
            ([start], Gemini.Failure.cutOff),
            ([start, #"{"error":{"code":"resource_exhausted","message":"x"},"event_type":"error"}"#], .limitReached),
            ([start, #"{"interaction":{"id":"v","status":"failed"},"event_type":"interaction.completed"}"#], .busy)
        ] {
            let server = FakeGemini(.raw(events))
            await #expect(throws: failure) {
                for try await _ in server.gemini.answer(.init(model: "m", instructions: "", steps: []), key: "KEY") {}
            }
        }
    }

    // MARK: What it's told

    @Test func theTutorSeesTheCardAndWhetherItsAnswerWasSeen() async throws {
        let (store, cards) = library(), kit = try TutorKit(FakeGemini(.says("Hm."), .says("Yes."), .says("So."), .says("Done.")), store: store)
        kit.tutor.follow(cards[0].id)
        await kit.ask("Why?")
        var said = try #require(kit.server.requests.last).said
        #expect(said.count == 2 && said[1] == "Why?")
        #expect(said[0].contains("How long does BFS take?") && said[0].contains("O(n + m)") && said[0].contains("Graphs"))
        #expect(said[0].contains("hasn't seen the answer yet") && said[0].contains("The card is new to them"))
        let instructions = try #require(kit.server.requests.last?.body.objectValue?["system_instruction"]?.stringValue)
        #expect(instructions.contains("never give it away") && instructions.contains("ask whether they want a hint"))
        #expect(instructions.contains("Only the learner rates cards") && instructions.contains(TutorPrompt.standard))

        // In the middle of a chat, it's told only once, and only what's new.
        await kit.ask("And now?", hasSeenAnswer: true)
        said = try #require(kit.server.requests.last).said
        #expect(said.count == 4 && said[2].contains("has seen the answer") && !said[2].contains("BFS"))
        await kit.ask("Go on", hasSeenAnswer: true)
        #expect(kit.server.requests.last?.said.count == 5)

        // As does a change to the card.
        store.write([Block(.title, "How long does DFS take?")], on: .front, of: cards[0].id)
        await kit.ask("Hm", hasSeenAnswer: true)
        said = try #require(kit.server.requests.last).said
        #expect(said[5].contains("DFS") && !said[5].contains("has seen the answer"))
        // Gemini gets its own steps back as they came.
        let steps = try #require(kit.server.requests.last).steps
        #expect(steps.filter { $0.objectValue?["signature"] == "SIGNED" }.count == 3)
    }

    @Test func whatTheLearnerWroteInTheSettingsIsUsed() async throws {
        let kit = try TutorKit(FakeGemini(.says("Hi.")))
        kit.settings.set("Talk like a pirate.", forKey: TutorPrompt.storageKey)
        kit.settings.set(TutorModel.carbon.rawValue, forKey: TutorModel.storageKey)
        kit.tutor.follow(nil)
        await kit.ask("Hello")
        let body = try #require(kit.server.requests.first?.body.objectValue), instructions = try #require(body["system_instruction"]?.stringValue)
        #expect(instructions.contains("Talk like a pirate.") && !instructions.contains(TutorPrompt.standard))
        #expect(instructions.contains("never give it away"))
        #expect(body["model"] == "gemini-4-carbon")
        #expect(kit.server.requests.first?.said.first?.contains("hasn't attached a card or a deck") == true)
        #expect(kit.tutor.conversation.chat.title == "Hello")
    }

    @Test func picturesAndQuotesGoAlong() async throws {
        let (store, cards) = library(), kit = try TutorKit(FakeGemini(.says("Line 2 is wrong.")), store: store)
        kit.tutor.follow(cards[0].id)
        let picture = try #require(store.pictures.add(TestImage.data(40, 20)))
        kit.tutor.conversation.draftPictures = [picture]
        kit.tutor.conversation.draftQuote = "So $x$\nholds"
        await kit.ask("Is this correct?")
        let request = try #require(kit.server.requests.first), content = try #require(request.steps.first?.objectValue?["content"]?.arrayValue)
        let image = try #require(content.compactMap(\.objectValue).first { $0["type"] == "image" })
        #expect(image["mime_type"] == "image/png" && image["file"] == nil)
        #expect(image["data"]?.stringValue.flatMap { Data(base64Encoded: $0) } == store.pictures.data(of: picture))
        #expect(request.said.last == "About this part of your answer:\n> So $x$\n> holds\n\nIs this correct?")
        // The image isn't saved a second time with the chat.
        let saved = String(decoding: try JSONEncoder().encode(kit.tutor.conversation.chat), as: UTF8.self)
        #expect(saved.contains(picture.file) && saved.count < 5000)
        #expect(kit.tutor.conversation.chat.messages.first?.pictures == [picture] && kit.tutor.conversation.draftPictures.isEmpty)
    }

    @Test func imagesOnTheCardGoAlongToo() async throws {
        let store = LibraryStore(fileURL: nil), deck = store.createDeck("Images"), picture = try #require(store.pictures.add(TestImage.data(40, 20)))
        let id = try #require(store.addCards([CardText(front: [Block(.title, "What is it?"), .image(picture)], back: [Block(.title, "A")])], toDeck: deck.id).first)
        let kit = try TutorKit(FakeGemini(.says("A hint?")), store: store)
        kit.tutor.follow(id)
        await kit.ask("Help")
        #expect(kit.server.requests.first?.steps.first?.objectValue?["content"]?.arrayValue?.contains { $0.objectValue?["type"] == "image" } == true)
    }

    // MARK: Which chat

    @Test func eachCardHasAChatOfItsOwnForTheDay() async throws {
        let (store, cards) = library(), kit = try TutorKit(FakeGemini(.says("One."), .says("Two."), .says("Three."), .says("Four.")), store: store)
        kit.tutor.follow(cards[0].id)
        await kit.ask("About BFS")
        let first = kit.tutor.conversation.id
        kit.tutor.follow(cards[1].id)
        #expect(kit.tutor.conversation.id != first && kit.tutor.conversation.chat.messages.isEmpty)
        await kit.ask("About trees")
        #expect(kit.server.requests.last?.said.contains("About BFS") == false)

        // As when a rating is undone, or the card comes back after Again. Even after quitting.
        kit.tutor.follow(cards[0].id)
        #expect(kit.tutor.conversation.id == first && kit.answers == ["One."])
        kit.reopen()
        kit.tutor.follow(cards[0].id)
        #expect(kit.tutor.conversation.id == first)
        await kit.ask("More")
        #expect(kit.server.requests.last?.said.filter { !$0.contains("<app>") } == ["About BFS", "More"])

        kit.clock.now += 86_400
        kit.tutor.follow(cards[0].id)
        #expect(kit.tutor.conversation.id != first && kit.tutor.conversation.chat.messages.isEmpty)
        // The earlier one can still be read, but not written in.
        let earlier = try #require(store.chats.all.first { $0.id == first })
        kit.tutor.show(earlier)
        #expect(kit.answers == ["One.", "Three."] && !kit.tutor.canCarryOn(earlier))
        // Only what's read is kept of it.
        kit.reopen()
        #expect(store.chats[first]?.steps.isEmpty == true && store.chats[first]?.messages.count == 4)
    }

    @Test func aChatThatNothingWasWrittenInIsntKept() throws {
        let (store, cards) = library(), kit = try TutorKit(FakeGemini(), store: store)
        for card in cards { kit.tutor.follow(card.id) }
        kit.tutor.follow(nil)
        #expect(store.chats.all.isEmpty)
    }

    @Test func anAnswerIsFinishedInAChatThatWasLeft() async throws {
        let (store, cards) = library(), kit = try TutorKit(FakeGemini(.says("Slowly ", "but surely.", pause: .milliseconds(30))), store: store)
        kit.tutor.follow(cards[0].id)
        kit.tutor.conversation.draft = "Why?"
        kit.tutor.conversation.send(hasSeenAnswer: false)
        let left = kit.tutor.conversation
        kit.tutor.follow(cards[1].id)
        for _ in 0..<100 where left.isAnswering { try await Task.sleep(for: .milliseconds(20)) }
        #expect(left.chat.messages.last?.text == "Slowly but surely." && kit.tutor.conversation.chat.messages.isEmpty)
        #expect(store.chats[left.id]?.messages.count == 2)
    }

    @Test func aDeletedCardsChatsGoWithItForGood() async throws {
        let (store, cards) = library(), kit = try TutorKit(FakeGemini(.says("One.")), store: store)
        kit.tutor.follow(cards[0].id)
        await kit.ask("Hi")
        store.deleteCard(cards[0].id)
        #expect(store.chats.all.count == 1)
        store.emptyBin()
        #expect(store.chats.all.isEmpty)
    }

    // MARK: Going wrong, and stopping

    @Test func aFailureCanBeTriedAgain() async throws {
        let kit = try TutorKit(FakeGemini(.failing(429, "Quota"), .says("Hello.")))
        // Or it would be asked again without that first.
        kit.tutor.stopSearching()
        kit.tutor.follow(nil)
        await kit.ask("Hi")
        #expect(kit.tutor.conversation.state == .failed(try #require(Gemini.Failure.limitReached.errorDescription)))
        #expect(kit.tutor.conversation.chat.messages.count == 1)
        kit.tutor.conversation.tryAgain()
        await kit.settle()
        #expect(kit.answers == ["Hello."] && kit.tutor.conversation.state == .idle)
        #expect(kit.server.requests.map { $0.said.count } == [2, 2])
    }

    @Test func withoutAKeyNothingIsSent() async throws {
        let kit = try TutorKit(FakeGemini(.says("No.")), hasKey: false)
        kit.tutor.follow(nil)
        await kit.ask("Hi")
        #expect(kit.tutor.conversation.state == .failed("Add your Gemini API key in the settings first.") && kit.server.requests.isEmpty)
    }

    @Test func stoppingKeepsWhatWasWritten() async throws {
        let kit = try TutorKit(FakeGemini(.says("One ", "two ", "three ", "four", pause: .milliseconds(120)), .says("Fine.")))
        kit.tutor.follow(nil)
        kit.tutor.conversation.draft = "Count"
        kit.tutor.conversation.send(hasSeenAnswer: false)
        for _ in 0..<200 where !kit.tutor.conversation.reply.contains("two") { try await Task.sleep(for: .milliseconds(10)) }
        kit.tutor.conversation.stop()
        #expect(!kit.tutor.conversation.isAnswering && kit.answers.first?.hasPrefix("One two") == true && kit.answers.first?.contains("four") == false)
        try await Task.sleep(for: .milliseconds(400))
        #expect(kit.answers.count == 1)
        await kit.ask("Go on")
        #expect(kit.server.requests.last?.said.contains { $0.contains("stopped your answer here") && $0.contains("One two") } == true)
    }

    /// Only a whole answer says what it cost, so one that's stopped is estimated. It used to count as free.
    @Test func aStoppedAnswerCountsTowardsTheLimit() async throws {
        let kit = try TutorKit(FakeGemini(.says("One ", "two ", "three ", "four", pause: .milliseconds(120)), .says("Fine.")))
        kit.tutor.follow(nil)
        kit.tutor.conversation.draft = "Count"
        kit.tutor.conversation.send(hasSeenAnswer: false)
        for _ in 0..<200 where !kit.tutor.conversation.reply.contains("One") { try await Task.sleep(for: .milliseconds(10)) }
        kit.clock.now += 10
        kit.tutor.conversation.stop()
        let cost = kit.tutor.conversation.chat.cost
        // 2,300 tokens in 10 seconds, and the instructions and tools it read.
        #expect(cost > 2300 * 7.5 / 1_000_000 && cost < 0.05)
        #expect(kit.tutor.spending.spent(in: kit.clock.now) == cost && kit.store.chats.all.first?.cost == cost)
        // Once only, and a whole one is still counted as Gemini says.
        kit.tutor.conversation.stop()
        try await Task.sleep(for: .milliseconds(400))
        #expect(kit.tutor.conversation.chat.cost == cost)
        await kit.ask("Go on")
        #expect(abs(kit.tutor.conversation.chat.cost - cost - TutorModel.helium.cost(of: .init(input: 1000, output: 100, thought: 100), on: kit.clock.now)) < 1e-9)
    }

    /// A picture's data is long, but it's only read as a picture.
    @Test func theSizeOfARequestIsEstimated() {
        let picture: Value = ["type": "image", "data": .string(String(repeating: "A", count: 1_000_000))]
        let request = Gemini.Request(model: "x", instructions: String(repeating: "a", count: 4000), steps: [Gemini.input([picture, Gemini.text(String(repeating: "b", count: 400))])])
        #expect((2200...2300).contains(request.size))
    }

    @Test func theKeyIsNeverSaved() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LibraryStore(fileURL: folder.appending(path: "library.json"))
        store.finishReview()
        let kit = try TutorKit(FakeGemini(.failing(400, "\(TutorKit.secret) is wrong"), .says("Hi.")), store: store)
        // Or it would be asked again without that first.
        kit.tutor.stopSearching()
        kit.tutor.follow(nil)
        await kit.ask("Hi")
        #expect(kit.tutor.conversation.state == .failed("… is wrong"))
        kit.tutor.conversation.tryAgain()
        await kit.settle()
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.filter { $0.pathExtension == "json" }
        #expect(files.count == 2)
        for file in files { #expect(try !String(contentsOf: file, encoding: .utf8).contains(TutorKit.secret)) }
        #expect(!"\(kit.settings.dictionaryRepresentation())".contains(TutorKit.secret))
    }

    // MARK: Commands

    @Test func theMenuOffersUsageFilesAndModels() {
        let writing = ["Code block", "Equation block", "Inline code", "Inline equation"]
        #expect(ChatCommand.matching("").map(\.name) == ["Usage", "File", "Google"] + writing)
        #expect(ChatCommand.matching("", models: TutorModel.allCases, levels: [.low, .high]).map(\.name) == ["Usage", "File", "Thinking", "Anthropic", "Google"] + writing)
        #expect(ChatCommand.matching("latex") == [.write(.equation), .write(.inlineEquation)] && ChatCommand.matching("code") == [.write(.code), .write(.inlineCode)])
        #expect(ChatCommand.list(of: .google, TutorModel.allCases) == [.back(.google)] + TutorModel.gemini.map(ChatCommand.model))
        #expect(ChatCommand.list(of: .anthropic, TutorModel.allCases) == [.back(.anthropic), .model(.sonnet), .model(.opus)])
        #expect(ChatCommand.matching("hi", levels: [.low, .high]) == [.level(.high)] && ChatCommand.matching("eff", levels: [.low]) == [.group(.thinking)])
        #expect(ChatCommand.matching("gemini 4 c") == [.model(.carbon)] && ChatCommand.matching("goo") == [.group(.google)])
        #expect(ChatCommand.matching("US") == [.usage] && ChatCommand.matching("cost") == [.usage] && ChatCommand.matching("pic") == [.file])
        #expect(ChatCommand.matching("h") == [.model(.helium), .model(.hydrogen)] && ChatCommand.matching("gemini n") == [.model(.neon)])
        #expect(ChatCommand.matching("2").isEmpty)
    }

    /// Gemini's documentation asks for everything the last model said to be sent on as it was.
    @Test func aChatCanSwitchModelsPartWay() async throws {
        let (store, cards) = library()
        let usage = #""total_input_tokens":1000000,"total_cached_tokens":0,"total_output_tokens":0,"total_thought_tokens":0"#
        let kit = try TutorKit(FakeGemini(.says("A queue.", usage: usage), .says("A tree.", usage: usage), .says("Hi.", usage: usage)), store: store)
        kit.tutor.follow(cards[0].id)
        await kit.ask("Why?")
        kit.tutor.conversation.use(.carbon)
        await kit.ask("And then?")
        #expect(kit.server.requests.map { $0.body.objectValue?["model"] } == ["gemini-helium", "gemini-4-carbon"])
        #expect(kit.server.requests[1].steps.contains(["type": "thought", "signature": "SIGNED"]))
        #expect(abs(kit.tutor.conversation.chat.cost - 5.5) < 1e-9)

        // The next card's chat goes by the settings, and only has what it cost itself. The month has both.
        kit.tutor.follow(cards[1].id)
        #expect(kit.tutor.conversation.chat.model == "gemini-helium" && kit.tutor.conversation.chat.cost == 0)
        await kit.ask("What is it?")
        #expect(abs(kit.tutor.conversation.chat.cost - 1.5) < 1e-9 && abs(kit.tutor.spending.spent(in: kit.clock.now) - 7) < 1e-9)
        kit.reopen()
        kit.tutor.follow(cards[0].id)
        #expect(kit.tutor.conversation.chat.model == "gemini-4-carbon" && abs(kit.tutor.conversation.chat.cost - 5.5) < 1e-9)
    }

    /// Also before anything is written in it, but only that chat.
    @Test func aModelPickedInAnEmptyChatStaysThere() throws {
        let (store, cards) = library(), kit = try TutorKit(FakeGemini(), store: store), tutor = kit.tutor
        tutor.follow(cards[0].id)
        tutor.conversation.use(.neon)
        // As when the panel is closed and opened again.
        tutor.follow(cards[0].id)
        #expect(tutor.conversation.chat.model == "gemini-4-neon" && tutor.currentModel == .helium)
        #expect(tutor.model(for: cards[0].id, or: .helium) == .neon && tutor.model(for: cards[1].id, or: .helium) == .helium)
        tutor.follow(cards[1].id)
        #expect(tutor.conversation.chat.model == "gemini-helium")
        tutor.follow(cards[0].id)
        #expect(tutor.conversation.chat.model == "gemini-helium")
    }

    /// Until something is written in it, a chat goes by the settings.
    @Test func anEmptyChatTakesTheModelFromTheSettings() async throws {
        let (store, cards) = library(), kit = try TutorKit(FakeGemini(.says("A queue.")), store: store)
        kit.tutor.follow(cards[0].id)
        kit.settings.set(TutorModel.neon.rawValue, forKey: TutorModel.storageKey)
        kit.tutor.follow(cards[0].id)
        #expect(kit.tutor.conversation.chat.model == "gemini-4-neon" && kit.tutor.todaysChat(of: cards[0].id) == nil)
        await kit.ask("Why?")
        kit.settings.set(TutorModel.carbon.rawValue, forKey: TutorModel.storageKey)
        kit.tutor.follow(cards[1].id)
        kit.tutor.follow(cards[0].id)
        // The button shows this one's model.
        #expect(kit.tutor.conversation.chat.model == "gemini-4-neon" && kit.tutor.todaysChat(of: cards[0].id)?.model == "gemini-4-neon")
        kit.clock.now += 2 * 86_400
        #expect(kit.tutor.todaysChat(of: cards[0].id) == nil)
    }

    // MARK: Cost

    @Test func costsGoByTheModelAndWhatWasReadBefore() {
        let usage = Gemini.Usage(input: 1_000_000, cached: 500_000, output: 60_000, thought: 40_000)
        let today = Date(timeIntervalSince1970: 1_798_000_000), later = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(abs(TutorModel.helium.cost(of: usage, on: today) - (0.75 + 0.0375 + 0.75)) < 1e-9)
        #expect(abs(TutorModel.carbon.cost(of: usage, on: today) - (2 + 0.1 + 2)) < 1e-9)
        // From 12 January 2027, what it keeps costs a quarter more the first time.
        #expect(abs(TutorModel.helium.cost(of: usage, on: later) - (0.9375 + 0.0375 + 0.75)) < 1e-9)
        #expect(TutorModel.helium.cost(of: .init(input: 1000), on: later) == TutorModel.helium.cost(of: .init(input: 1000), on: today))
        #expect(0.0.dollarText == "$0" && 0.004.dollarText == "Under $0.01" && 1.239.dollarText == "$1.24")
    }

    @Test func eachChatSaysWhatItCostAndTheMonthHasALimit() async throws {
        let big = #""total_input_tokens":600000,"total_output_tokens":20000"#
        let kit = try TutorKit(FakeGemini(.says("One.", usage: big), .says("Two.")))
        kit.clock.now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 12)))
        kit.settings.set(1.0, forKey: TutorSpending.limitKey)
        kit.tutor.follow(nil)
        await kit.ask("Hi")
        #expect(abs(kit.tutor.conversation.chat.cost - 1.05) < 1e-9)
        #expect(abs(kit.tutor.spending.spent(in: kit.clock.now) - 1.05) < 1e-9)
        await kit.ask("More")
        #expect(kit.server.requests.count == 1)
        #expect(kit.tutor.conversation.state == .failed("You've reached your limit of $1 for December. You can change it in the settings."))
        // A new month starts from nothing, and it's remembered after quitting.
        #expect(TutorSpending(settings: kit.settings).reachedLimit(on: kit.clock.now) == 1)
        #expect(TutorSpending(settings: kit.settings).reachedLimit(on: kit.clock.now + 31 * 86_400) == nil)
        kit.settings.set(0.0, forKey: TutorSpending.limitKey)
        kit.tutor.conversation.tryAgain()
        await kit.settle()
        #expect(kit.answers == ["One.", "Two."])
    }

    // MARK: Seeing the answer

    @Test func anAnswerCountsAsSeenAfterTwoSeconds() {
        let clock = TutorKit.Clock(), ids = [UUID(), UUID()], session = StudySession(cards: ids, now: { clock.now })
        session.isFlipped = true
        clock.now += 1.5
        #expect(!session.hasSeenAnswer(of: ids[0]))
        session.isFlipped = false
        session.isFlipped = true
        clock.now += 1.5
        // Two short looks aren't a long one.
        #expect(!session.hasSeenAnswer(of: ids[0]))
        clock.now += 1
        #expect(session.hasSeenAnswer(of: ids[0]))
        session.isFlipped = false
        #expect(session.hasSeenAnswer(of: ids[0]) && !session.hasSeenAnswer(of: ids[1]))

        // Rating brings up the next card before it's turned back.
        session.isFlipped = true
        clock.now += 5
        session.rate(.good)
        #expect(!session.hasSeenAnswer(of: ids[1]))
        session.isFlipped = true
        clock.now += 1
        session.select(ids[0])
        #expect(!session.hasSeenAnswer(of: ids[1]))
    }
}
