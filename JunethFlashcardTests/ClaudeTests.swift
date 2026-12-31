import AppKit
import Foundation
import MCP
import SwiftUI
import Testing
@testable import JunethFlashcard

/// The tutor's chat with Claude in place of Gemini, by a fake Claude Code.
@MainActor
struct ClaudeTests {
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

    private func kit(
        _ claude: FakeClaude, _ gemini: FakeGemini = FakeGemini(), model: TutorModel = .sonnet, hasKey: Bool = true, craft: ((UserDefaults) -> Craft)? = nil
    ) throws -> TutorKit {
        let kit = try TutorKit(gemini, store: store, hasKey: hasKey, craft: craft, claude: claude.code)
        kit.settings.set(model.rawValue, forKey: TutorModel.storageKey)
        kit.tutor.follow(card.id)
        return kit
    }

    private func json(_ value: Value) -> String { MemoryTools.json(value) }
    private func title(_ text: String) -> Value { [["kind": "title", "text": .string(text)]] }
    private func delete(_ id: Card.ID) -> (String, String) { ("delete_card", json(["card_id": .string(id.uuidString)])) }

    private func waitUntil(_ isTrue: () -> Bool) async { for _ in 0..<300 where !isTrue() { try? await Task.sleep(for: .milliseconds(10)) } }

    private func start(_ kit: TutorKit, _ text: String) {
        kit.tutor.conversation.draft = text
        kit.tutor.conversation.send(hasSeenAnswer: false)
    }

    private func problem(_ kit: TutorKit) -> String? { if case .failed(let problem) = kit.tutor.conversation.state { problem } else { nil } }

    // MARK: Choosing it

    @Test func itsOnlyOfferedWithTheScriptInPlace() throws {
        let claude = FakeClaude(), kit = try kit(claude, model: .sonnet)
        #expect(kit.tutor.models.map(\.name) == ["Gemini Helium", "Gemini Hydrogen", "Gemini Neon", "Gemini Carbon", "Claude Sonnet", "Claude Opus"])
        #expect(kit.tutor.conversation.chat.model == "claude-sonnet")
        #expect(ChatCommand.matching("clau", models: kit.tutor.models) == [.model(.sonnet), .model(.opus)])
        #expect(ChatCommand.matching("op", models: kit.tutor.models) == [.model(.opus)])

        // Without it, as on any other Mac, there's no trace of Claude, also if it was chosen before.
        claude.isInPlace = false
        #expect(kit.tutor.models == TutorModel.gemini && kit.tutor.currentModel == .helium && !kit.tutor.hasClaude)
        kit.tutor.conversation.catchUp()
        #expect(kit.tutor.conversation.chat.model == "gemini-helium")
        #expect(ChatCommand.matching("clau", models: kit.tutor.models).isEmpty)
        #expect(!ClaudeCode.none.isInPlace())
    }

    @Test func theSettingsHaveItToo() async throws {
        for (isInPlace, detail, other) in [(true, "Anthropic's everyday model", "Fast, and works on the free tier"), (false, "Fast, and works on the free tier", "Anthropic's everyday model")] {
            let kit = try kit(FakeClaude(isInPlace: isInPlace), model: .sonnet)
            let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 1100, height: 1400), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(key: kit.key, isStudying: false, start: .tutor).environment(store).environment(\.tutor, kit.tutor).defaultAppStorage(kit.settings))
            window.orderBack(nil)
            defer { window.close() }
            for _ in 0..<50 where window.control(detail) == nil { try await Task.sleep(for: .milliseconds(50)) }
            #expect(window.control(detail) != nil && window.control(other) == nil)
            #expect((window.control("Use your Claude plan") != nil) == isInPlace)
        }
    }

    // MARK: Versions and thinking

    @Test func itSaysWhichVersionsAndLevelsThereAre() async throws {
        let claude = FakeClaude([.says(["Hi."])], [.says(["Hey."])]), kit = try kit(claude, model: .opus), tutor = kit.tutor
        // Before it's known, there's no number, rather than one that may be wrong.
        #expect(tutor.name(of: .opus) == "Claude Opus" && tutor.conversation.level == nil && tutor.conversation.levels.isEmpty)
        claude.models = ["opus": "claude-opus-7-1", "sonnet": "claude-sonnet-6", "haiku": "claude-haiku-5-5"]
        await tutor.learnModels()
        #expect(tutor.name(of: .opus) == "Claude Opus 7.1" && tutor.name(of: .sonnet) == "Claude Sonnet 6")
        // One it says that the app doesn't know is left out.
        #expect(tutor.conversation.levels == [.low, .medium, .high, .xhigh, .max] && tutor.conversation.level == .medium)
        #expect(claude.requests.isEmpty)

        tutor.conversation.think(.max)
        await kit.ask("Hi")
        #expect(claude.requests.last?.effort == "max" && claude.requests.last?.model == "opus")
        // It's kept with the chat, and for the next time the app is open.
        kit.reopen()
        #expect(kit.tutor.name(of: .opus) == "Claude Opus 7.1")
        kit.tutor.follow(card.id)
        #expect(kit.tutor.conversation.level == .max)
        // Gemini takes the nearest below, and Claude has its own back.
        kit.tutor.conversation.use(.carbon)
        #expect(kit.tutor.conversation.level == .high)
        kit.tutor.conversation.use(.opus)
        #expect(kit.tutor.conversation.level == .max)
        // Another chat has the standard one.
        kit.tutor.follow(nil)
        #expect(kit.tutor.conversation.level == .medium)
    }

    /// The learner's copy can be from before there were levels. Then there are none to choose, and nothing more is sent.
    @Test func anOlderScriptStillWorks() async throws {
        let claude = FakeClaude(
            [.writes(#"{"type":"stream_event","event":{"type":"message_start","message":{"model":"claude-sonnet-5-6"}},"parent_tool_use_id":null}"#), .says(["Hi."])]
        ), kit = try kit(claude, model: .sonnet)
        await kit.tutor.learnModels()
        #expect(kit.tutor.conversation.level == nil && kit.tutor.name(of: .sonnet) == "Claude Sonnet")
        await kit.ask("Hi")
        #expect(kit.answers == ["Hi."] && claude.requests.last?.arguments.count == 3)
        // Each answer says which model gave it.
        #expect(kit.tutor.name(of: .sonnet) == "Claude Sonnet 5.6")
    }

    @Test func versionsAreReadFromWhatTheServicesCallThem() {
        for (id, version) in [
            ("claude-opus-5-6", "5.6"), ("claude-sonnet-5", "5"), ("claude-opus-4-5-20251101", "4.5"), ("global.anthropic.claude-opus-5-6", "5.6"),
            ("gemini-4-neon", "4"), ("gemini-4.1-helium-preview", "4.1"), ("gemini-helium", nil), ("claude-opus", nil)
        ] as [(String, String?)] { #expect(TutorModel.version(in: id) == version, "\(id)") }
        #expect(TutorModel.gemini.map { $0.name(as: nil) } == ["Gemini Helium", "Gemini 4 Hydrogen", "Gemini 4 Neon", "Gemini 4 Carbon"])
        #expect(TutorModel.helium.name(as: "gemini-4.1-helium") == "Gemini 4.1 Helium" && TutorModel.opus.name(as: "claude-opus-5-6") == "Claude Opus 5.6")
    }

    /// Google's own list, which is what the `/` menu shows for the model in use.
    @Test func geminisModelsHaveGooglesLevels() throws {
        let kit = try TutorKit(FakeGemini()), conversation = kit.tutor.conversation
        for (model, levels, standard) in [
            (.carbon, [.low, .medium, .high], .medium),
            (.neon, [.low, .medium, .high, .xhigh], .high),
            (.hydrogen, [.low, .medium, .high, .xhigh], .high),
            (.helium, [.minimal, .low, .medium, .high, .xhigh], .high)
        ] as [(TutorModel, [ThinkingLevel], ThinkingLevel)] {
            conversation.use(model)
            #expect(conversation.levels == levels && conversation.level == standard, "\(model)")
            #expect(ChatCommand.list(of: .thinking, kit.tutor.models, conversation.levels) == [.back(.thinking)] + levels.map(ChatCommand.level), "\(model)")
        }
    }

    @Test func geminisLevelIsSentToo() async throws {
        let kit = try TutorKit(FakeGemini(.says("Hi."), .says("Hey."), .says("Yo.")))
        func sent() -> Value? { kit.server.requests.last?.body.objectValue?["generation_config"] }
        #expect(kit.tutor.conversation.level == .high)
        await kit.ask("Hi")
        #expect(sent() == ["thinking_level": "high"])
        kit.tutor.conversation.think(.minimal)
        await kit.ask("Hi")
        #expect(sent() == ["thinking_level": "minimal"])
        // Only Helium takes that one.
        kit.tutor.conversation.use(.carbon)
        await kit.ask("Hi")
        #expect(sent() == ["thinking_level": "low"] && kit.tutor.conversation.levels == [.low, .medium, .high])
    }

    @Test func onlyModelsThatCanBeUsedAreOffered() async throws {
        let claude = FakeClaude(), kit = try kit(claude, model: .sonnet), tutor = kit.tutor
        func rows() async throws -> (menu: Bool, note: Bool) {
            let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 1100, height: 1400), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(key: kit.key, isStudying: false, start: .tutor).environment(store).environment(\.tutor, tutor).defaultAppStorage(kit.settings))
            window.orderBack(nil)
            defer { window.close() }
            for _ in 0..<50 where window.control("Instructions") == nil { try await Task.sleep(for: .milliseconds(50)) }
            return (window.control(tutor.currentModel.name) != nil, window.control("Add a Gemini API key to choose one") != nil)
        }
        #expect(tutor.models == TutorModel.gemini + TutorModel.claude && tutor.currentModel == .sonnet)
        #expect(try await rows() == (true, false))
        tutor.isClaudeOn = false
        #expect(tutor.models == TutorModel.gemini && tutor.currentModel == .helium)
        try kit.key.remove()
        #expect(tutor.models.isEmpty && ChatCommand.start(tutor.models) == [.usage, .file] + [.code, .equation, .inlineCode, .inlineEquation].map(ChatCommand.write))
        #expect(try await rows() == (false, true))
        // What was chosen is still there once it can be used again.
        tutor.isClaudeOn = true
        #expect(tutor.models == TutorModel.claude && tutor.currentModel == .sonnet)
        #expect(try await rows() == (true, false))
        // Without a key, Gemini's never the standard one, nor offered in a chat.
        kit.settings.set("gemini-4-neon", forKey: TutorModel.storageKey)
        #expect(tutor.currentModel == .sonnet && !tutor.hasGemini)
    }

    @Test func itCanBeTurnedOff() async throws {
        let claude = FakeClaude([.says(["Hi."])]), kit = try kit(claude, FakeGemini(.says("Hello."), .says("Hey.")))
        await kit.ask("Hint?")
        kit.tutor.isClaudeOn = false
        #expect(kit.tutor.canHaveClaude && kit.tutor.models == TutorModel.gemini && kit.tutor.currentModel == .helium)
        // A chat that Claude has begun shows the model that would go on with it, also on the button.
        #expect(kit.tutor.conversation.model == .helium && kit.tutor.model(for: card.id, or: .helium) == .helium)
        // Until it does, the chat is still Claude's.
        #expect(kit.tutor.conversation.chat.model == "claude-sonnet")
        kit.tutor.isClaudeOn = true
        #expect(kit.tutor.conversation.model == .sonnet && kit.tutor.model(for: card.id, or: .sonnet) == .sonnet)
        kit.tutor.isClaudeOn = false
        await kit.ask("And now?")
        #expect(kit.answers == ["Hi.", "Hello."] && claude.requests.count == 1 && kit.tutor.conversation.chat.model == "gemini-helium")
        kit.tutor.follow(store.deck(deck.id)!.cards[1].id)
        #expect(kit.tutor.conversation.chat.model == "gemini-helium")

        // It stays that way, and what was chosen is still there once it's on again.
        kit.reopen()
        #expect(!kit.tutor.isClaudeOn)
        kit.tutor.isClaudeOn = true
        #expect(kit.tutor.currentModel == .sonnet)
    }

    /// Without a key, there's no other model to go on with.
    @Test func withNothingElseItSaysThatItsOff() async throws {
        let claude = FakeClaude([.says(["Hi."])]), kit = try kit(claude)
        await kit.ask("Hint?")
        try kit.key.remove()
        kit.tutor.isClaudeOn = false
        #expect(kit.tutor.conversation.model == .sonnet)
        await kit.ask("And now?")
        #expect(problem(kit)?.contains("turn it on in the settings") == true && claude.requests.count == 1 && kit.server.requests.isEmpty)
    }

    /// From the tutor, they open at its card, which is last.
    @Test func theSettingsOpenAtTheTutors() async throws {
        let kit = try TutorKit(FakeGemini())
        for (start, shown, other) in [(SettingsSection.general, "Appearance", "Default model"), (.tutor, "Default model", "Appearance")] {
            let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 1100, height: 900), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = NSHostingView(rootView: SettingsView(key: kit.key, isStudying: false, start: start)
                .environment(kit.store).environment(\.tutor, kit.tutor).defaultAppStorage(kit.settings))
            window.orderBack(nil)
            for _ in 0..<60 where window.control(shown) == nil { try await Task.sleep(for: .milliseconds(25)) }
            #expect(window.control(shown) != nil && window.control(other) == nil)
        }
    }

    /// Haiku used to be there. It must never become Gemini, which costs something.
    @Test func whatStillHasHaikuGoesOnWithSonnet() async throws {
        #expect(TutorModel.named("claude-haiku") == .sonnet && TutorModel.named("claude-opus") == .opus && TutorModel.named("gemini-gone") == nil)
        let claude = FakeClaude([.says(["Go on."])]), gemini = FakeGemini(), kit = try kit(claude, gemini)
        kit.settings.set("claude-haiku", forKey: TutorModel.storageKey)
        #expect(kit.tutor.currentModel == .sonnet)
        var chat = TutorChat(cardID: card.id, title: "Old", model: "claude-haiku", startedOn: kit.clock.now)
        chat.messages = [.init(sender: .you, text: "Hello", date: kit.clock.now)]
        kit.tutor.show(chat)
        await kit.ask("And now?")
        #expect(kit.answers == ["Go on."] && claude.requests.map(\.model) == ["sonnet"] && gemini.requests.isEmpty)
        #expect(kit.tutor.model(for: card.id, or: .opus) == .sonnet)
    }

    @Test func sonnetTakesOverFromHeliumOnce() throws {
        let claude = FakeClaude(isInPlace: false), kit = try TutorKit(FakeGemini(), store: store, claude: claude.code)
        #expect(kit.tutor.currentModel == .helium)
        // Without a choice, or with the one that was the standard until there was a switch.
        claude.isInPlace = true
        #expect(kit.tutor.currentModel == .sonnet)
        kit.settings.set("gemini-helium", forKey: TutorModel.storageKey)
        kit.reopen()
        #expect(kit.tutor.currentModel == .sonnet)
        // From then on, choosing Helium is a choice. So is any other.
        kit.settings.set("gemini-helium", forKey: TutorModel.storageKey)
        kit.reopen()
        #expect(kit.tutor.currentModel == .helium && kit.tutor.hasClaude)
        kit.settings.set("gemini-4-neon", forKey: TutorModel.storageKey)
        #expect(kit.tutor.currentModel == .neon)
    }

    // MARK: What it's told

    @Test func itGetsWhatGeminiGets() async throws {
        let topic = store.topic(named: "what a cycle is")
        store.setPrerequisites([.topic(topic.id)], of: card.id)
        let claude = FakeClaude([.says(["Think of ", "a **family** tree."])], [.says(["Yes."])]), kit = try kit(claude)
        kit.settings.set("Be funny.", forKey: TutorPrompt.storageKey)
        await kit.ask("Give me a hint")
        #expect(kit.answers == ["Think of a **family** tree."])

        let request = try #require(claude.requests.first)
        #expect(request.model == "sonnet" && request.arguments.count == 3)
        #expect(request.instructions.contains("Until they have, never give it away") && request.instructions.contains("Be funny.") && request.instructions.contains(CardFormat.guide))
        #expect(request.instructions.contains("WebSearch") && !request.instructions.contains("Google Search") && !request.instructions.contains("comes with the video itself"))
        let opening = request.texts[0]
        #expect(opening.contains("What is a tree?") && opening.contains("Connected, no cycles") && opening.contains("hasn't seen the answer yet"))
        #expect(opening.contains("what a cycle is") && opening.contains("test first"))
        #expect(request.texts.last == "<learner>\nGive me a hint\n</learner>")

        // The next one has all of it again, and what's new.
        await kit.ask("Is this one?", hasSeenAnswer: true)
        #expect(claude.requests[1].instructions == request.instructions)
        #expect(Array(claude.requests[1].texts.prefix(3)) == request.texts + ["<tutor>\nThink of a **family** tree.\n</tutor>"])
        #expect(claude.requests[1].texts[3].contains("has seen the answer") && claude.requests[1].texts.last == "<learner>\nIs this one?\n</learner>")
        #expect(kit.server.requests.isEmpty && kit.server.formRequests.isEmpty)
    }

    /// Whichever model the chat has, and without a Gemini key.
    @Test(arguments: [TutorModel.opus, .helium]) func claudeWorksOutThePrerequisitesFirst(model: TutorModel) async throws {
        let picture = try #require(store.pictures.add(TestImage.data(40, 20)))
        store.write([Block(.title, "What is a tree?"), .image(picture)], on: .front, of: card.id)
        let known = store.topic(named: "what a cycle is"), claude = FakeClaude([.says(["Hi."])]), gemini = FakeGemini(.says("Hi.")), kit = try kit(claude, gemini, model: model, hasKey: model == .helium)
        // One that doesn't fit the form is sent back, and it tries again.
        claude.addForm(.uses([("answer", #"{"title":"Trees"}"#)]), .uses([("answer", #"{"title":"Trees in graphs","prerequisites":[{"name":"cycles in a graph","other_names":["loops"]}],"teaches":[]}"#)]))
        claude.addForm(#"{"matches":[{"needed":1,"item":101}],"taught":[],"same":[]}"#)
        await kit.ask("Explain")
        #expect(kit.answers == ["Hi."] && store.card(card.id)?.prerequisites == [.topic(known.id)] && store.card(card.id)?.name == "Trees in graphs")
        #expect(gemini.formRequests.isEmpty && kit.tutor.prerequisites.states.isEmpty)

        let forms = claude.formRequests
        try #require(forms.count == 2)
        #expect(forms.map(\.model) == ["sonnet", "sonnet"] && forms.allSatisfy { $0.instructions.contains("calling the tool answer once") })
        #expect(forms[0].text.contains(AssumedKnowledge.checklist) && forms[0].content.last?.objectValue?["type"] == "image" && !forms[0].text.contains("<learner>"))
        #expect(forms[1].text.contains("1. Topic: what a cycle is") && claude.results.first?.text.contains("doesn't fit") == true)
        // It costs nothing, and doesn't count for the month. Only Gemini's own answer does.
        #expect((kit.tutor.conversation.chat.cost == 0) == model.isClaude && (kit.tutor.spending.spent(in: kit.clock.now) == 0) == model.isClaude)
        let opening = model.isClaude ? claude.requests.first?.texts.first : gemini.requests.first?.said.first
        #expect(opening?.contains("what a cycle is") == true)
    }

    @Test func geminiWorksThemOutWhileClaudeIsOff() async throws {
        let claude = FakeClaude(), gemini = FakeGemini(.says("Hi.")), kit = try kit(claude, gemini)
        kit.tutor.isClaudeOn = false
        kit.tutor.follow(card.id)
        gemini.addForm(PrerequisiteTests.needs([("what a cycle is", [])]))
        gemini.addForm(PrerequisiteTests.matches())
        #expect(kit.tutor.prerequisites.canWork)
        try await kit.tutor.prerequisites.find(card.id)
        #expect(gemini.formRequests.first?.body.objectValue?["model"] == "gemini-helium" && claude.formRequests.isEmpty && store.card(card.id)?.prerequisites?.count == 1)
        try kit.key.remove()
        #expect(!kit.tutor.prerequisites.canWork)
        kit.tutor.isClaudeOn = true
        #expect(kit.tutor.prerequisites.canWork)
    }

    /// It isn't Gemini's turn then, as that would cost something without asking.
    @Test func whenItCantWorkThemOutTheChatGoesOn() async throws {
        let claude = FakeClaude([.says(["Hi."])]), kit = try kit(claude)
        claude.addForm(.limit(resets: 1_790_000_000), .fails(code: "rate_limit", message: "You've hit your limit"))
        try? await kit.tutor.prerequisites.find(card.id)
        guard case .failed(let problem) = kit.tutor.prerequisites.states[card.id] else { return #expect(Bool(false), "It didn't fail") }
        #expect(problem.contains("used up your Claude plan") && store.card(card.id)?.prerequisites == nil)
        await kit.ask("Explain")
        // It works them out itself then.
        #expect(kit.answers == ["Hi."] && kit.server.formRequests.isEmpty && claude.formRequests.count == 2)
        #expect(claude.requests.first?.texts.first?.contains("Do that with set_prerequisites") == true)
    }

    // MARK: Its tools

    @Test func itHasTheTutorsToolsAndTheAppRunsThem() async throws {
        let notes = FakeCraft(isLocked: false), suite = "craft-\(UUID().uuidString)"
        let cards: Value = ["deck_id": .string(deck.id.uuidString), "cards": [["front": title("What is a forest?"), "back": title("Trees")]]]
        let claude = FakeClaude(
            [.says(["On it."]), .uses([("add_cards", json(cards)), ("search_topics", #"{"text":"cycle"}"#), ("craft_read", #"{"id":"5"}"#), ("read_card", "{}")]), .says(["Done."])],
            [.says(["Yes."])]
        )
        let kit = try kit(claude, craft: { Craft(keychain: TutorKey(service: suite, label: "Craft"), settings: $0, configuration: notes.configuration, browse: { _ in }) })
        defer { kit.craft.disconnect() }
        kit.craft.connect(notes.link)
        await waitUntil { kit.craft.state == .connected }
        await kit.ask("Add a card on forests from my notes")

        let offered = try #require(claude.tools.first).compactMap(\.objectValue)
        #expect(offered.map { $0["name"] } == (TutorTools.all + kit.craft.tools).map { $0.objectValue?["name"] })
        for tool in LibraryTools.all { #expect(offered.first { $0["name"]?.stringValue == tool.name }?["inputSchema"] == tool.inputSchema) }
        #expect(claude.results.map(\.isError) == [false, false, false, true] && claude.results[2].text.contains("BFS uses a queue"))
        #expect(store.deck(deck.id)?.cards.last?.title == "What is a forest?")
        let message = try #require(kit.tutor.conversation.chat.messages.last)
        #expect(message.text == "On it.\n\nDone." && message.notes.map(\.text) == ["Added 1 card to “Graphs”"])

        // It knows later what it did and what it read.
        await kit.ask("Thanks")
        #expect(claude.requests[1].text.contains("<tool>\nadd_cards") && claude.requests[1].text.contains("BFS uses a queue"))
    }

    @Test func deletingWaitsForAYesAndIsAskedOnce() async throws {
        let ids = deck.id, others = try #require(store.deck(ids)).cards.map(\.id)
        for isYes in [false, true] {
            let claude = FakeClaude([.uses([delete(others[0]), delete(others[1])]), .says(["All right."])]), kit = try kit(claude)
            start(kit, "Delete both")
            await waitUntil { kit.tutor.conversation.question != nil }
            #expect(kit.tutor.conversation.question?.things == ["the card “What is a tree?”", "the card “What is a leaf?”"])
            try await Task.sleep(for: .milliseconds(80))
            #expect(store.card(others[0]) != nil && claude.results.isEmpty)
            kit.tutor.conversation.decide(isYes)
            await kit.settle()
            #expect(kit.tutor.conversation.question == nil && claude.results.map(\.isError) == [!isYes, !isYes])
            #expect(others.allSatisfy { (store.card($0) == nil) == isYes })
            #expect(claude.results[0].text.contains(isYes ? "Recently deleted" : "said no"))
        }
    }

    @Test func manyCardsNeedAPlan() async throws {
        let many: Value = ["deck_id": .string(deck.id.uuidString), "cards": .array((0..<21).map { ["front": title("Q\($0)"), "back": title("A")] })]
        let claude = FakeClaude(
            [.uses([("add_cards", json(many)), ("propose_cards", #"{"topics":[{"topic":"Trees","cards":21}]}"#)]), .says(["Is that right?"])],
            [.uses([("add_cards", json(many))]), .says(["Made them."])]
        )
        let kit = try kit(claude)
        await kit.ask("Make cards on trees")
        #expect(claude.results.map(\.isError) == [true, false] && store.deck(deck.id)?.cards.count == 2)
        #expect(kit.tutor.conversation.chat.messages.last?.plan == [.init(topic: "Trees", count: 21)])
        await kit.ask("Make them")
        #expect(store.deck(deck.id)?.cards.count == 23)
    }

    @Test func theToolsOnlyOpenToTheTicketAndOnlyForTheAnswer() async throws {
        let door = try await ToolDoor(tools: TutorTools.all) { _ in ToolReply(text: "Done") }
        let call = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_decks"}}"#, port = "\(door.port)"
        for ticket in [nil, "", "wrong"] { #expect(try await FakeClaude.send(port: port, ticket: ticket, call).0 == 403) }
        let (status, body) = try await FakeClaude.send(port: port, ticket: door.ticket, call)
        #expect(status == 200 && String(decoding: body, as: UTF8.self).contains("Done"))
        #expect(try await FakeClaude.send(port: port, ticket: door.ticket, method: "GET", "").0 == 405)
        #expect(try await FakeClaude.send(port: port, ticket: door.ticket, "{").0 == 400)
        #expect(try await FakeClaude.send(port: port, ticket: door.ticket, #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#).0 == 202)
        let long = #"{"jsonrpc":"2.0","id":1,"method":"ping","params":{"x":"\#(String(repeating: "é", count: 300_000))"}}"#
        #expect(try await FakeClaude.send(port: port, ticket: door.ticket, long).0 == 200)
        door.close()
        try await Task.sleep(for: .milliseconds(50))
        await #expect(throws: URLError.self) { try await FakeClaude.send(port: port, ticket: door.ticket, call) }
    }

    // MARK: While it answers

    @Test func stoppingEndsClaudeCodeAndKeepsWhatItSaid() async throws {
        let claude = FakeClaude([.says(["A tree is"]), .waits], [.says(["Fine."])]), kit = try kit(claude)
        start(kit, "Explain")
        await waitUntil { kit.tutor.conversation.reply == "A tree is" }
        // It's shown as it's written.
        #expect(kit.tutor.conversation.state == .writing)
        kit.tutor.conversation.stop()
        #expect(kit.tutor.conversation.state == .idle && kit.answers == ["A tree is"])
        await waitUntil { claude.timesStopped == 1 }
        #expect(claude.timesStopped == 1)
        await kit.ask("Go on")
        #expect(claude.requests[1].text.contains("The learner stopped your answer here:\nA tree is"))
        #expect(claude.timesStopped == 1 && kit.answers.last == "Fine.")
    }

    @Test func stoppingAtTheQuestionDeletesNothing() async throws {
        let claude = FakeClaude([.uses([delete(card.id)]), .waits]), kit = try kit(claude)
        start(kit, "Delete it")
        await waitUntil { kit.tutor.conversation.question != nil }
        kit.tutor.conversation.stop()
        await waitUntil { !claude.results.isEmpty }
        #expect(store.card(card.id) != nil && kit.tutor.conversation.question == nil && !kit.tutor.conversation.isAnswering)
        #expect(claude.results.first?.isError == true)
    }

    @Test func picturesComeAlong() async throws {
        let claude = FakeClaude([.says(["A graph."])]), kit = try kit(claude)
        kit.tutor.conversation.draftPictures = [try #require(store.pictures.add(TestImage.data(300, 200)))]
        await kit.ask("What's this?")
        let source = try #require(claude.requests.first?.content.compactMap { $0.objectValue?["source"]?.objectValue }.first)
        #expect(source["type"] == "base64" && ["image/png", "image/jpeg", "image/webp"].contains(source["media_type"]?.stringValue))
        let data = try #require(source["data"]?.stringValue.flatMap { Data(base64Encoded: $0) })
        #expect(NSImage(data: data) != nil)
        // The saved chat only names it.
        #expect(!json(.array(kit.tutor.conversation.chat.steps)).contains("base64"))
    }

    @Test func aChatGoesOnAfterReopeningAndBetweenTheModels() async throws {
        let claude = FakeClaude([.uses([("create_deck", #"{"title":"Flows"}"#)]), .says(["Claude's first."])], [.says(["Claude's second."])])
        let gemini = FakeGemini(.calls(("list_decks", "{}")), .says("Gemini's answer.")), kit = try kit(claude, gemini)
        await kit.ask("One")
        kit.reopen()
        kit.tutor.follow(card.id)
        #expect(kit.answers == ["Claude's first."] && kit.tutor.conversation.chat.model == "claude-sonnet")

        kit.tutor.conversation.use(.helium)
        await kit.ask("Two")
        // Gemini gets only steps of its own kind, with what Claude did in words.
        let steps = try #require(gemini.requests.first).steps
        #expect(steps.allSatisfy { $0.objectValue?["type"] == "user_input" })
        #expect(gemini.requests[0].said.contains { $0.contains("create_deck") && $0.contains("Claude's first.") })

        kit.tutor.conversation.use(.sonnet)
        await kit.ask("Three")
        #expect(kit.answers == ["Claude's first.", "Gemini's answer.", "Claude's second."] && claude.requests[1].model == "sonnet")
        let told = claude.requests[1].text
        for part in ["<learner>\nOne\n</learner>", "<tutor>\nClaude's first.\n</tutor>", "<learner>\nTwo\n</learner>", "list_decks gave: ", "<tutor>\nGemini's answer.\n</tutor>"] { #expect(told.contains(part)) }
        #expect(!told.contains("SIGNED"))
    }

    // MARK: When it can't

    @Test func onlyGeminiCanWatchAVideo() async throws {
        let link = "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
        let claude = FakeClaude([.says(["I can't see it."])]), gemini = FakeGemini(.says("It's a song.")), kit = try kit(claude, gemini)
        await kit.ask("Explain \(link)")
        #expect(problem(kit) == "Only Gemini can watch videos." && kit.tutor.conversation.offer == .geminiForVideo)
        #expect(claude.requests.isEmpty && gemini.requests.isEmpty)
        kit.tutor.conversation.askGemini()
        await kit.settle()
        #expect(kit.answers == ["It's a song."] && kit.tutor.conversation.offer == nil)
        #expect(json(.array(gemini.requests[0].steps)).contains(#""type":"video""#))
        // Only this chat has switched.
        #expect(kit.tutor.conversation.chat.model == "gemini-helium" && kit.tutor.currentModel == .sonnet)

        // Or it does without. It's only asked about once for each message.
        kit.tutor.conversation.use(.sonnet)
        await kit.ask("And \(link) too")
        #expect(kit.tutor.conversation.offer == .geminiForVideo)
        kit.tutor.conversation.tryAgain()
        await kit.settle()
        #expect(kit.answers.last == "I can't see it." && claude.requests[0].text.contains("a video that you can't watch: \(link)"))
    }

    @Test func itSaysPlainlyWhyItCantAnswer() async throws {
        let reset = Date.now.addingTimeInterval(3 * 86_400).timeIntervalSince1970
        let cases: [([FakeClaude.Act], ClaudeCode.Failure)] = [
            ([.writes(#"{"type":"juneth","error":"not installed"}"#)], .notInstalled),
            ([.fails(code: "authentication_failed", message: "Not logged in · Please run /login")], .signedOut),
            ([.fails(code: "authentication_failed", message: "Failed to authenticate: OAuth session expired and could not be refreshed")], .signedOut),
            ([.limit(resets: reset), .fails(code: "rate_limit", message: "You've hit your session limit · resets 3:45pm")], .usedUp(until: Date(timeIntervalSince1970: reset))),
            ([.fails(code: "rate_limit", message: "You've hit your Opus limit · resets 3:45pm")], .usedUp(until: nil)),
            ([.fails(code: "invalid_request", message: "Claude Opus is not available with the Claude Pro plan. If you have updated your subscription plan recently, run /logout and /login")], .modelNotInPlan),
            ([.fails(code: "server_error", message: "API Error: Repeated 529 Overloaded errors.")], .busy),
            ([.fails(code: "unknown", message: "Unable to connect to API. Check your internet connection")], .offline),
            ([.writes(#"{"type":"result","subtype":"error_max_turns","is_error":true,"errors":[]}"#)], .tooLong),
            ([.dies], .cutOff)
        ]
        for (acts, failure) in cases {
            let claude = FakeClaude(acts), kit = try kit(claude)
            await kit.ask("Hi")
            #expect(problem(kit) == failure.errorDescription, "\(failure)")
            // It never switches by itself.
            #expect(kit.tutor.conversation.offer == .gemini && kit.tutor.conversation.chat.model == "claude-sonnet" && kit.server.requests.isEmpty)
        }
        #expect(ClaudeCode.Failure.usedUp(until: Date(timeIntervalSince1970: reset)).errorDescription?.contains("It resets on") == true)
    }

    @Test func theScriptCanGoMissing() async throws {
        let claude = FakeClaude([.says(["One."])]), gemini = FakeGemini(.says("Two.")), kit = try kit(claude, gemini)
        await kit.ask("Hi")
        claude.isInPlace = false
        await kit.ask("And?")
        #expect(problem(kit) == "Claude isn't set up on this Mac." && claude.requests.count == 1)
        kit.tutor.conversation.askGemini()
        await kit.settle()
        #expect(kit.answers == ["One.", "Two."])
    }

    @Test func whatWasDoneBeforeAFailureIsntDoneTwice() async throws {
        let claude = FakeClaude([.uses([("create_deck", #"{"title":"Flows"}"#)]), .fails(code: "overloaded", message: "Busy")], [.says(["There."])]), kit = try kit(claude)
        await kit.ask("Make a deck")
        #expect(kit.tutor.conversation.notes.map(\.text) == ["Made the deck “Flows”"])
        kit.tutor.conversation.tryAgain()
        await kit.settle()
        #expect(claude.requests[1].text.contains("create_deck") && claude.requests[1].text.contains("don't do anything twice"))
        #expect(kit.tutor.conversation.chat.messages.last?.notes.count == 1 && kit.answers == ["There."])
    }

    @Test func onlyLinksItFoundAreKept() async throws {
        let claude = FakeClaude([.searches(#"Links: [{"title":"Trees","url":"https://example.org/trees"}]"#), .says(["See [this](https://example.org/trees) and [that](https://made.up/x)."])]), kit = try kit(claude)
        await kit.ask("Where can I read more?")
        #expect(kit.answers == ["See [this](https://example.org/trees) and that."])
    }

    // MARK: What it costs

    @Test func itDoesntCountForTheMonth() async throws {
        store.setPrerequisites([], of: card.id)
        let claude = FakeClaude([.says(["Hi."])]), kit = try kit(claude)
        // Not even once the limit for Gemini has been reached.
        kit.tutor.spending.add(5, on: kit.clock.now)
        kit.settings.set(5.0, forKey: TutorSpending.limitKey)
        await kit.ask("Hi")
        #expect(kit.answers == ["Hi."] && kit.tutor.conversation.chat.cost == 0 && kit.tutor.spending.spent(in: kit.clock.now) == 5)
    }

    @Test func eachModelHasALogoOfItsOwn() async throws {
        let look = ChatLook(.dark)
        var seen: Set<Data> = []
        for model in TutorModel.allCases {
            let logo = ModelLogo(model: model, size: 17).foregroundStyle(look.text).frame(width: 40, height: 40).background(look.back.color())
            let image = try #require(ImageRenderer(content: logo).cgImage)
            seen.insert(try #require(image.dataProvider?.data as Data?))
            // Claude's aren't named after elements.
            #expect((model.element == nil) == model.isClaude)
        }
        #expect(seen.count == TutorModel.allCases.count)
        let list = VStack(alignment: .leading, spacing: 0) {
            ForEach(TutorModel.allCases) { model in
                HStack(spacing: Spacing.sm) {
                    ModelLogo(model: model, size: 13).foregroundStyle(look.muted).frame(width: 24)
                    Text(model.name).font(.system(size: 14))
                    Spacer()
                    ModelLogo(model: model, size: 17).frame(width: TutorButton.size, height: TutorButton.size)
                }
                .frame(height: 40)
            }
        }
        #expect(try await Snapshot.draw(list.padding(20).foregroundStyle(look.text).background(look.back.color()), CGSize(width: 260, height: 340), .dark, name: "logos").colors > 3)
    }

    @Test(arguments: [ColorScheme.light, .dark]) func howItLooks(scheme: ColorScheme) async throws {
        let look = ChatLook(scheme)
        func draw(_ kit: TutorKit, _ name: String, isListShown: Bool = false) async throws -> NSBitmapImageRep {
            let view = TutorPanel(tutor: kit.tutor, look: look, isWriting: .constant(false), hasSeenAnswer: { false }, openSettings: {}, close: {}, isListShown: isListShown)
                .environment(\.pictures, store.pictures).padding(12).background(look.back.mixed(with: look.ink, 0.12).color())
            return try await Snapshot.draw(view, CGSize(width: 440, height: 460), scheme, name: name)
        }
        let kit = try kit(FakeClaude([.says(["A tree is **connected**."])], [.limit(resets: Date.now.timeIntervalSince1970 + 60), .fails(code: "rate_limit", message: "You've hit your session limit")]), model: .sonnet)
        await kit.ask("Hi")
        await kit.ask("And a forest?")
        #expect(try await draw(kit, "claude-used-up").colors > 6)
        #expect(try await draw(kit, "claude-list", isListShown: true).colors > 3)
        await kit.ask("https://youtu.be/dQw4w9WgXcQ")
        #expect(try await draw(kit, "claude-video").colors > 6)
        let empty = try self.kit(FakeClaude(), hasKey: false)
        #expect(try await draw(empty, "claude-no-key").colors > 4)
    }
}

/// The script itself, with a fake program in the place of Claude Code.
struct ClaudeScriptTests {
    private static let script = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "scripts/claude.sh")

    /// Runs it with a home folder of its own, which has this program as Claude Code.
    private func code(_ program: String) throws -> (ClaudeCode, home: URL) {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), bin = home.appending(path: ".local/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try Data(program.utf8).write(to: home.appending(path: "program"))
        let standIn = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "claude-code.sh")
        try FileManager.default.createSymbolicLink(at: bin.appending(path: "claude"), withDestinationURL: standIn)
        return (ClaudeCode { true } run: { arguments, input, output in
            let process = Process()
            process.executableURL = URL(filePath: "/bin/zsh")
            process.arguments = [Self.script.path] + arguments
            process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin", "TMPDIR": home.path, "ANTHROPIC_API_KEY": "a-key"]
            (process.standardInput, process.standardOutput) = (input, output)
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
                process.terminationHandler = { _ in done.resume() }
                do { try process.run() } catch { done.resume(throwing: error) }
            }
        }, home)
    }

    private func answer(_ code: ClaudeCode, model: String = "sonnet", effort: ThinkingLevel? = nil) async throws -> String {
        var text = ""
        for try await case .text(let more) in code.answer(.init(model: model, instructions: "-Teach \"well\"\n$HOME", content: [["type": "text", "text": "Hi"]], tools: [], effort: effort), use: { _ in ToolReply(text: "") }) { text += more }
        return text
    }

    @Test func itStartsClaudeCodeWithNothingButTheTutorsTools() async throws {
        let (code, home) = try code(#"""
        print -rl -- "$@" > $HOME/arguments; env > $HOME/environment; cat > $HOME/message; cp tools.json $HOME/tools; pwd > $HOME/folder
        print -r -- '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hello"}}}'
        print -r -- '{"type":"result","subtype":"success","is_error":false}'
        """#)
        defer { try? FileManager.default.removeItem(at: home) }
        #expect(try await answer(code) == "Hello")
        func read(_ name: String) throws -> String { try String(contentsOf: home.appending(path: name), encoding: .utf8) }
        let arguments = try read("arguments"), environment = try read("environment")
        #expect(arguments.contains("--system-prompt=-Teach \"well\"\n$HOME\n") && arguments.contains("--model\nsonnet\n"))
        #expect(arguments.contains("--tools\nWebSearch\n") && arguments.contains("--allowedTools\nWebSearch\nmcp__juneth__*\n--permission-mode\ndontAsk\n"))
        for flag in ["--strict-mcp-config", "--restricted", "--setting-sources\n\n", "--disable-slash-commands", "--no-session-persistence"] { #expect(arguments.contains(flag)) }
        for setting in ["CLAUDE_CODE_DISABLE_CLAUDE_MDS=1", "CLAUDE_CODE_DISABLE_AUTO_MEMORY=1", "ENABLE_CLAUDEAI_MCP_SERVERS=false", "CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS=0"] { #expect(environment.contains(setting)) }
        // It goes by the plan, never by a key.
        #expect(!environment.contains("a-key"))
        #expect(try read("message").contains(#""text":"Hi""#) && read("message").split(separator: "\n").count == 1)
        // The ticket is only in a file, and that's gone again.
        let ticket = try #require(try read("tools").firstMatch(of: /Bearer ([A-Z0-9-]+)/)?.1)
        #expect(!arguments.contains(ticket))
        for _ in 0..<100 where FileManager.default.fileExists(atPath: try read("folder").trimmingCharacters(in: .newlines)) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!FileManager.default.fileExists(atPath: try read("folder").trimmingCharacters(in: .newlines)))
    }

    @Test func itPassesOnHowMuchToThink() async throws {
        let (code, home) = try code(#"""
        print -rl -- "$@" > $HOME/arguments; env > $HOME/environment
        print -r -- '{"type":"result","subtype":"success","is_error":false}'
        """#)
        defer { try? FileManager.default.removeItem(at: home) }
        func arguments() throws -> String { try String(contentsOf: home.appending(path: "arguments"), encoding: .utf8) }
        _ = try await answer(code)
        #expect(!(try arguments().contains("--effort")))
        for level in ThinkingLevel.allCases where level != .minimal {
            _ = try await answer(code, effort: level)
            #expect(try arguments().contains("--effort=\(level.rawValue)\n--system-prompt="))
        }
        // Not one of Claude's, so Claude Code isn't started.
        try FileManager.default.removeItem(at: home.appending(path: "arguments"))
        await #expect(throws: ClaudeCode.Failure.cutOff) { try await answer(code, effort: .minimal) }
        #expect(!FileManager.default.fileExists(atPath: home.appending(path: "arguments").path))
    }

    @Test func itSaysWhichModelsThereAre() async throws {
        let (code, home) = try code(#"""
        print -rl -- "$@" > $HOME/arguments; env > $HOME/environment; cat > $HOME/message
        print -r -- '{"type":"control_response","response":{"response":{"models":[{"value":"opus","resolvedModel":"claude-opus-5-6","supportedEffortLevels":["low","max"]},{"value":"x"}]}}}'
        """#)
        defer { try? FileManager.default.removeItem(at: home) }
        #expect(await code.models() == ["opus": .init(id: "claude-opus-5-6", levels: [.low, .max])])
        func read(_ name: String) throws -> String { try String(contentsOf: home.appending(path: name), encoding: .utf8) }
        // It only introduces itself, so there's nothing for a model to answer.
        #expect(try read("message").contains(#""subtype":"initialize""#) && !read("message").contains(#""type":"user""#))
        #expect(try read("arguments").contains("--tools\n\n") && read("arguments").contains("--restricted") && !read("environment").contains("a-key"))
    }

    @Test func closingTheAppsEndStopsClaudeCode() async throws {
        let (code, home) = try code(#"echo $$ > $HOME/pid; print -r -- '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hello"}}}'; while true; do sleep 0.1; done"#)
        defer { try? FileManager.default.removeItem(at: home) }
        for try await case .text in code.answer(.init(model: "opus", instructions: "", content: [], tools: []), use: { _ in ToolReply(text: "") }) { break }
        let pid = try #require(Int32(try String(contentsOf: home.appending(path: "pid"), encoding: .utf8).trimmingCharacters(in: .newlines)))
        // From inside the sandbox, one that's there can't be reached either, but the error is another.
        func isRunning() -> Bool { kill(pid, 0) == 0 || errno != ESRCH }
        for _ in 0..<200 where isRunning() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!isRunning())
    }

    /// It once waited for the app to close its end while the question was still coming, and sometimes took the question for that.
    @Test(.timeLimit(.minutes(1))) func theQuestionAlwaysArrives() async throws {
        let (code, home) = try code(#"""
        print -r -- '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"'$(wc -c | tr -d ' ')'"}}}'
        print -r -- '{"type":"result","subtype":"success","is_error":false}'
        """#)
        defer { try? FileManager.default.removeItem(at: home) }
        let lengths = await withTaskGroup(of: Int?.self) { group in
            for number in 1...40 {
                group.addTask {
                    var text = ""
                    let question: Value = ["type": "text", "text": .string(String(repeating: "x", count: number * 10_000))]
                    let answer = code.answer(.init(model: "sonnet", instructions: "", content: [question], tools: []), use: { _ in ToolReply(text: "") })
                    do { for try await case .text(let more) in answer { text += more } } catch { return nil }
                    return Int(text).map { $0 - number * 10_000 }
                }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
        // All of each came, and the rest of the message is always the same.
        #expect(lengths.count == 40 && !lengths.contains(nil) && Set(lengths).count == 1)
    }

    @Test func itRefusesAnythingElse() async throws {
        let (code, home) = try code("touch $HOME/started")
        defer { try? FileManager.default.removeItem(at: home) }
        await #expect(throws: ClaudeCode.Failure.cutOff) { try await answer(code, model: "sonnet; ls") }
        #expect(!FileManager.default.fileExists(atPath: home.appending(path: "started").path))
        // One that ends without a word.
        await #expect(throws: ClaudeCode.Failure.cutOff) { try await answer(code) }
        #expect(FileManager.default.fileExists(atPath: home.appending(path: "started").path))
    }
}
