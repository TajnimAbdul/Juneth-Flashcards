import Foundation
import MCP
import SwiftUI
import Testing
@testable import JunethFlashcard

/// What a single answer took, and where it's shown.
@MainActor
struct AnswerUsageTests {
    private let store = LibraryStore(fileURL: nil)
    private let card: Card.ID

    init() {
        let deck = store.createDeck("Graphs")
        card = store.addCards([CardText(front: [Block(.title, "What is a tree?")], back: [Block(.title, "Connected, no cycles")])], toDeck: deck.id)[0]
        store.setPrerequisites([], of: card)
    }

    private func kit(_ server: FakeGemini = FakeGemini(), claude: FakeClaude? = nil) throws -> TutorKit {
        let kit = try TutorKit(server, store: store, claude: claude?.code ?? .none)
        kit.settings.set((claude == nil ? TutorModel.helium : .sonnet).rawValue, forKey: TutorModel.storageKey)
        kit.tutor.follow(card)
        return kit
    }

    private func usage(_ kit: TutorKit) -> AnswerUsage? { kit.tutor.conversation.chat.messages.last { $0.sender == .tutor }?.usage }

    /// What Claude Code writes as a message starts and ends, and at the very end.
    private static func start(_ input: Int, cached: Int) -> FakeClaude.Act {
        .writes(#"{"type":"stream_event","event":{"type":"message_start","message":{"model":"claude-sonnet-5-6","usage":{"input_tokens":2,"cache_creation_input_tokens":\#(input - 2),"cache_read_input_tokens":\#(cached),"output_tokens":1}}},"parent_tool_use_id":null}"#)
    }
    private static func end(_ output: Int) -> FakeClaude.Act {
        .writes(#"{"type":"stream_event","event":{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":\#(output)}},"parent_tool_use_id":null}"#)
    }
    private static func result(_ input: Int, cached: Int, _ output: Int, cost: Double) -> FakeClaude.Act {
        .writes(#"{"type":"result","subtype":"success","is_error":false,"result":"","total_cost_usd":\#(cost),"usage":{"input_tokens":\#(input),"cache_creation_input_tokens":0,"cache_read_input_tokens":\#(cached),"output_tokens":\#(output)}}"#)
    }

    @Test func allRoundsOfAnAnswerCount() async throws {
        let kit = try kit(FakeGemini(.calls(("list_decks", "{}")), .says("One deck."), .says("Hi.")))
        await kit.ask("How many decks?")
        let first = try #require(usage(kit))
        // 1000 and 50, then 1000 and 200.
        #expect(first.input == 2000 && first.output == 250 && first.total == 2250 && !first.isOnPlan && !first.isEstimated && first.preparation == nil)
        #expect(abs(try #require(first.cost) - kit.tutor.conversation.chat.cost) < 1e-12)
        // The next has its own.
        await kit.ask("Hi")
        #expect(usage(kit)?.input == 1000 && usage(kit)?.output == 200)
        #expect(kit.tutor.conversation.chat.messages[0].usage == nil)
        // It's kept with the chat, and those from before have none.
        let chat = try JSONDecoder().decode(TutorChat.self, from: JSONEncoder().encode(kit.tutor.conversation.chat))
        #expect(chat.messages.map(\.usage) == kit.tutor.conversation.chat.messages.map(\.usage))
    }

    @Test func aStoppedAnswerIsEstimated() async throws {
        let kit = try kit(FakeGemini(.says("One ", "two ", "three", pause: .milliseconds(60))))
        kit.tutor.conversation.draft = "Count"
        kit.tutor.conversation.send(hasSeenAnswer: false)
        for _ in 0..<200 where kit.tutor.conversation.reply.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        kit.tutor.conversation.stop()
        let usage = try #require(usage(kit))
        #expect(usage.isEstimated && usage.input > 0 && usage.cost == kit.tutor.conversation.chat.cost)
    }

    @Test func claudesCountsComeFromClaudeCode() async throws {
        let kit = try kit(claude: FakeClaude(
            [Self.start(900, cached: 0), .says(["Let me look."]), Self.end(20), Self.start(100, cached: 900), .says(["Done."]), Self.end(30), Self.result(1000, cached: 900, 50, cost: 0.0042)],
            [Self.start(500, cached: 1000), .says([String(repeating: "word ", count: 80)]), .waits]
        ))
        await kit.ask("Look")
        let whole = try #require(usage(kit))
        #expect(whole.input == 1900 && whole.output == 50 && whole.cost == 0.0042 && whole.isOnPlan && !whole.isEstimated)
        #expect(kit.tutor.conversation.chat.cost == 0 && kit.tutor.spending.spent(in: kit.clock.now) == 0)

        // Stopped, it never says what it took in the end.
        kit.tutor.conversation.draft = "More"
        kit.tutor.conversation.send(hasSeenAnswer: false)
        for _ in 0..<300 where kit.tutor.conversation.reply.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        kit.tutor.conversation.stop()
        let stopped = try #require(usage(kit))
        #expect(stopped.input == 1500 && stopped.output == 100 && stopped.isEstimated && stopped.cost == nil)
    }

    @Test func itsRunningCountAddsUpItsMessages() throws {
        var reader = ClaudeCode.Reader(), counts: [ClaudeCode.Usage] = []
        for act in [Self.start(900, cached: 0), Self.end(20), Self.start(100, cached: 900), Self.end(30)] {
            guard case .writes(let line) = act else { continue }
            try reader.take(JSONDecoder().decode(Value.self, from: Data(line.utf8))) { if case .used(let usage) = $0 { counts.append(usage) } }
        }
        #expect(counts.map(\.input) == [900, 900, 1900, 1900] && counts.map(\.output) == [1, 20, 21, 50])
    }

    @Test func aCardsPrerequisitesAreCountedApart() async throws {
        let server = FakeGemini(.says("Hi."))
        server.addForm(.says(#"{"needed":[],"teaches":[]}"#))
        let other = store.addCards([CardText(front: [Block(.title, "What is a leaf?")], back: [Block(.title, "Degree 1")])], toDeck: store.decks.last!.id)[0]
        let kit = try kit(server)
        kit.tutor.follow(other)
        await kit.ask("Hi")
        let usage = try #require(usage(kit)), preparation = try #require(usage.preparation)
        #expect(preparation > 0 && usage.input == 1000)
        #expect(abs(preparation + (usage.cost ?? 0) - kit.tutor.conversation.chat.cost) < 1e-12)
    }

    @Test func smallCostsAreShownInFull() {
        #expect([0, 0.00001, 0.00042, 0.0035, 0.0123, 1.5].map(\.smallDollarText) == ["$0", "Under $0.0001", "$0.0004", "$0.004", "$0.01", "$1.50"])
    }

    @Test(arguments: [ColorScheme.light, .dark]) func howItLooks(scheme: ColorScheme) async throws {
        let look = ChatLook(scheme)
        let all: [AnswerUsage?] = [
            .init(model: TutorModel.helium.rawValue, input: 12_480, output: 612, cost: 0.0071, preparation: 0.009), .init(model: TutorModel.sonnet.rawValue, input: 21_900, output: 1, cost: nil, isOnPlan: true, isEstimated: true), nil
        ]
        let settings = try kit().settings
        let view = VStack(spacing: 20) { ForEach(all.indices, id: \.self) { AnswerUsageCard(usage: all[$0], name: \.name, look: look, settings: settings) {} } }
            .padding(20).background(look.sheet.color())
        #expect(try await Snapshot.draw(view, CGSize(width: 300, height: 720), scheme, name: "answer-usage").colors > 3)
    }

    /// The learner chooses whether a plan's answers show what they'd cost.
    @Test(arguments: PlanUsage.allCases) func aPlansAnswersShowWhatTheLearnerChose(shown: PlanUsage) async throws {
        let claude = FakeClaude([.says(["Hi."]), Self.result(1000, cached: 900, 50, cost: 0.0042)]), kit = try kit(claude: claude)
        await kit.ask("Hi")
        kit.settings.set(shown.rawValue, forKey: PlanUsage.storageKey)
        let card = AnswerUsageCard(usage: usage(kit), name: \.name, look: ChatLook(.light), settings: kit.settings) {}
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: card)
        window.orderBack(nil)
        defer { window.close() }
        for _ in 0..<50 where window.control("Total, 1,950 tokens") == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(window.control("Total, 1,950 tokens") != nil)
        #expect((window.control("API price, $0.004") != nil) == (shown == .cost) && (window.control("Cost, Claude plan") != nil) == (shown == .tokens))
        #expect((window.control("Not charged, as it's on your Claude plan.") != nil) == (shown == .cost))
        _ = try Snapshot.draw(window, name: "plan-\(shown.rawValue)")
    }

    @Test func thatChoiceIsInTheBackups() throws {
        let kits = try (kit(), kit()), old = kits.0.settings, new = kits.1.settings
        old.set(PlanUsage.cost.rawValue, forKey: PlanUsage.storageKey)
        BackedUpSettings(from: old).apply(to: new)
        #expect(new.string(forKey: PlanUsage.storageKey) == PlanUsage.cost.rawValue)
        // One from before there was a choice leaves it alone.
        try JSONDecoder().decode(BackedUpSettings.self, from: Data("{}".utf8)).apply(to: new)
        #expect(new.string(forKey: PlanUsage.storageKey) == PlanUsage.cost.rawValue)
    }
}
