import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

/// Draws the chat to images. They're looked at while it's being built, and here it's enough that there's something on them.
@MainActor
@Suite(.serialized)
struct TutorPictureTests {
    static let answer = """
    You got 2 by **waiting until time 1** to start job 1. You can start it at time 0.

    | Job | $t_i$ | $d_i$ | Finishes |
    |---|---|---|---|
    | 1 | 1 | 2 | $0 + 1 = 1$ |
    | 2 | 10 | 10 | $1 + 10 = 11$ |

    1. Job 1 is **early**, so its lateness is $0$.
    2. Job 2 is late by
    $$
    \\ell_2 = \\max(0,\\, f_2 - d_2) = 11 - 10 = 1
    $$

    ### Drawn as a timeline
    ```
    time   0  1                          11
    room   [1][------------2------------]
    ```
    - Swapping *adjacent* jobs keeps `f` the same for all others.
    - See [Kleinberg & Tardos](https://example.com), chapter 4.

    > Is $\\frac{f_i}{d_i} \\le 1$ enough?
    """

    private func kit(_ replies: FakeGemini.Reply...) throws -> (TutorKit, Card) {
        let server = FakeGemini()
        replies.forEach(server.add)
        let store = LibraryStore(fileURL: nil), deck = store.createDeck("Algorithms")
        let id = store.addCards([CardText(front: [Block(.title, "Why is the minimum lateness 1?")], back: [Block(.title, "Start job 1 at 0")])], toDeck: deck.id)[0]
        let kit = try TutorKit(server, store: store)
        kit.tutor.follow(id)
        return (kit, store.card(id)!)
    }

    private func panel(_ kit: TutorKit, _ look: ChatLook) -> some View {
        TutorPanel(tutor: kit.tutor, look: look, isWriting: .constant(false), openSettings: {}, close: {})
            .environment(\.pictures, kit.store.pictures)
            .padding(12)
            .background(look.back.mixed(with: look.ink, 0.12).color())
    }

    @Test(arguments: [ColorScheme.light, .dark]) func aChatWithEverythingInIt(scheme: ColorScheme) async throws {
        let (kit, _) = try kit(.says(Self.answer), .failing(429, "Quota"))
        kit.tutor.conversation.draftQuote = "The minimum is $1$, as job 2 can't be on time."
        kit.tutor.conversation.draftPictures = [try #require(kit.store.pictures.add(TestImage.data(600, 300)))]
        await kit.ask("Shouldn't it be 2? I waited for job 1's slack, d − t = 1.")
        let image = try await Snapshot.draw(panel(kit, ChatLook(scheme)), CGSize(width: 440, height: 1180), scheme, name: "chat")
        #expect(image.colors > 12)

        await kit.ask("What's slack?")
        kit.tutor.conversation.draftQuote = "Job 2 is late by 1"
        kit.tutor.conversation.draft = "So for a longer question that goes on over a few lines, does the box grow with it as it should?"
        let failed = try await Snapshot.draw(panel(kit, ChatLook(scheme)), CGSize(width: 440, height: 700), scheme, name: "failed")
        #expect(failed.colors > 8)
    }

    @Test(arguments: [ColorScheme.light, .dark]) func anEmptyChat(scheme: ColorScheme) async throws {
        let (kit, _) = try kit()
        #expect(try await Snapshot.draw(panel(kit, ChatLook(scheme)), CGSize(width: 440, height: 520), scheme, name: "empty").colors > 4)
        try kit.key.remove()
        #expect(try await Snapshot.draw(panel(kit, ChatLook(scheme)), CGSize(width: 440, height: 520), scheme, name: "nokey").colors > 4)
    }

    @Test(arguments: [ColorScheme.light, .dark]) func earlierChats(scheme: ColorScheme) async throws {
        let (kit, card) = try kit(.says("One."), .says("Two."), .says("Three."))
        await kit.ask("Why?")
        kit.clock.now += 2 * 86_400
        kit.tutor.follow(card.id)
        await kit.ask("Why, again?")
        kit.tutor.follow(nil)
        await kit.ask("What should I study first, with the exam in two weeks?")
        let look = ChatLook(scheme)
        func panel(isListShown: Bool) -> some View {
            TutorPanel(tutor: kit.tutor, look: look, isWriting: .constant(false), openSettings: {}, close: {}, isListShown: isListShown)
                .padding(12).background(look.back.mixed(with: look.ink, 0.12).color())
        }
        #expect(kit.store.chats.all.count == 3)
        #expect(try await Snapshot.draw(panel(isListShown: true), CGSize(width: 440, height: 420), scheme, name: "list").colors > 4)
        // One from another day can be read, but not written in.
        kit.tutor.show(try #require(kit.store.chats.all.last))
        #expect(try await Snapshot.draw(panel(isListShown: false), CGSize(width: 440, height: 420), scheme, name: "earlier").colors > 3)
    }

    @Test(arguments: [ColorScheme.light, .dark]) func theUsageOverTheBox(scheme: ColorScheme) async throws {
        let (kit, _) = try kit(.says(Self.answer))
        await kit.ask("Shouldn't it be 2?")
        let look = ChatLook(scheme)
        for (name, spent, limit) in [("nolimit", 0.08, 0.0), ("usage", 1.29, 5), ("over", 4, 5)] {
            kit.tutor.spending.add(spent, on: kit.clock.now)
            kit.settings.set(limit, forKey: TutorSpending.limitKey)
            let view = TutorPanel(tutor: kit.tutor, look: look, isWriting: .constant(false), openSettings: {}, close: {}, isUsageShown: true)
                .padding(12).background(look.back.mixed(with: look.ink, 0.12).color())
            #expect(try await Snapshot.draw(view, CGSize(width: 440, height: 620), scheme, name: name).colors > 8)
        }
    }

    @Test(arguments: [ColorScheme.light, .dark]) func theSettings(scheme: ColorScheme) async throws {
        let (kit, _) = try kit()
        kit.tutor.spending.add(1.37, on: .now)
        kit.settings.set(5.0, forKey: TutorSpending.limitKey)
        // The card without the stage around it, as pictures have no glass in them. It starts further down, at the limit.
        let view = SettingsCard(section: .tutor, deck: SettingsDeck().deck, key: kit.key, isStudying: false, room: 580, start: 300)
            .environment(kit.store).environment(\.tutor, kit.tutor).defaultAppStorage(kit.settings).padding(30)
        #expect(try await Snapshot.draw(view, CGSize(width: 730, height: 640), scheme, name: "settings").colors > 4)
    }

    /// The whole study screen, with the chat beside the card.
    @Test(arguments: [ColorScheme.light, .dark]) func theStudyScreen(scheme: ColorScheme) async throws {
        let (kit, card) = try kit(.says("Do you want a hint?"))
        let screen = try await StudyScreen(store: kit.store, deck: kit.store.deck(containing: card.id)?.id, tutor: kit.tutor)
        defer { screen.window.close() }
        screen.window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        try await screen.settle(300)
        let name = scheme == .dark ? "dark" : "light"
        try await screen.press("j", code: 38, .command)
        await kit.ask("What is the answer?")
        try await screen.settle(900)
        #expect(try Snapshot.draw(screen.window, name: "study-\(name)").colors > 4)
    }
}

/// Uses the tutor's chat on the study screen, with real clicks and keys. With the typing tests, which run one at a time: all
/// tests share the app's queue of events, so clicks get in the way of another suite's drags, and a sheet takes the keyboard
/// from every other window.
extension TypingTests {
    private func library() -> (LibraryStore, Deck.ID) {
        let store = LibraryStore(fileURL: nil), deck = store.createDeck("Graphs")
        _ = store.addCards([
            CardText(front: [Block(.title, "How long does BFS take?")], back: [Block(.title, "O(n + m)")]),
            CardText(front: [Block(.title, "What is a tree?")], back: [Block(.title, "Connected, no cycles")])
        ], toDeck: deck.id)
        return (store, deck.id)
    }

    private func type(_ text: String, on screen: StudyScreen) async throws {
        for letter in text { try await screen.press(String(letter), code: letter == " " ? 49 : 0) }
    }

    @Test func theChatOpensTypesAndFollowsTheCard() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(.says("Do you want a hint?")), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        let first = try #require(screen.session.activeID)
        try await screen.click("Ask the tutor")
        #expect(await screen.becomes { screen.find("Message to the tutor") != nil && screen.find("Ask the tutor") == nil })
        try await screen.settle(400)

        // Space, J and L are letters here, and don't turn the card or rate it.
        try await type("j l", on: screen)
        #expect(kit.tutor.conversation.draft == "j l" && !screen.session.isFlipped)
        try await screen.press("\r", code: 36, .command)
        #expect(await screen.becomes { kit.answers == ["Do you want a hint?"] })
        #expect(kit.server.requests.first?.said.first?.contains("BFS") == true)
        #expect(kit.tutor.conversation.chat.cardID == first && kit.tutor.conversation.draft.isEmpty)

        // A click beside the chat gives the keys back to the card.
        try await screen.click(at: CGPoint(x: 60, y: 860))
        try await screen.press(" ", code: 49)
        #expect(await screen.becomes { screen.session.isFlipped })
        try await screen.settle(700)
        try await screen.press("l")
        #expect(await screen.becomes { screen.session.activeID != first })
        #expect(await screen.becomes { kit.tutor.conversation.chat.cardID == screen.session.activeID && kit.tutor.conversation.chat.messages.isEmpty })

        // Undoing the rating brings the chat back.
        try await screen.click("Good. Next review")
        #expect(await screen.becomes { screen.session.activeID == first && kit.answers == ["Do you want a hint?"] })

        try await screen.click("Close")
        #expect(await screen.becomes { screen.find("Message to the tutor") == nil && screen.find("Ask the tutor") != nil })
    }

    @Test func theShortcutOpensItAndEscapeClosesIt() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        #expect(await screen.becomes { screen.find("Message to the tutor") != nil })
        try await screen.settle(400)
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.find("Message to the tutor") == nil })
        #expect(!screen.hasLeft)
    }

    /// Escape closes the chat from anywhere, and does nothing more. Only the `/` menu and an equation go first.
    @Test(arguments: ["usage", "answer", "card"]) func escapeClosesItFromAnywhere(place: String) async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(.says("Do you want a hint?")), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        // In focus mode already, so that's where it goes back to.
        try await screen.press(".", code: 47, .command)
        try await screen.settle(500)
        try await screen.press("j", code: 38, .command)
        await kit.ask("How long?")
        try await screen.settle(500)
        switch place {
        case "usage":
            try await type("/us", on: screen)
            try await screen.press("\r", code: 36)
            #expect(await screen.becomes { screen.find("Close usage") != nil })
        case "answer":
            let answer = try #require(views(ChatText.AnswerView.self, in: screen.window.contentView!).first)
            #expect(screen.window.makeFirstResponder(answer))
        default:
            // Beside the dock.
            try await screen.click(at: CGPoint(x: 60, y: 860))
            #expect(await screen.becomes { !(screen.window.firstResponder is Composer.Field) })
        }
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.find("Message to the tutor") == nil })
        try await screen.settle(500)
        // Still in focus mode, with the queue away.
        #expect(screen.find("Exit focus") != nil || screen.find("Enter focus mode") == nil)
        #expect(!screen.hasLeft && !screen.session.isFlipped)
    }

    @Test func whileACardIsWrittenOnEscapeEndsThatFirst() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        try await screen.settle(500)
        try await screen.press("e", code: 14, .command)
        #expect(await screen.becomes { store.cardBeingWritten != nil })
        try await screen.settle(300)
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { store.cardBeingWritten == nil })
        #expect(screen.find("Message to the tutor") != nil)
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.find("Message to the tutor") == nil })
    }

    /// It opens in focus mode, and closing it brings back what was there.
    @Test(arguments: [false, true]) func theChatComesWithFocusMode(isInspectorOpen: Bool) async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        if isInspectorOpen { try await screen.click("Show inspector") }
        #expect(screen.find("Enter focus mode") != nil)
        try await screen.press("j", code: 38, .command)
        #expect(await screen.becomes { screen.find("Enter focus mode") == nil && screen.find("Hide inspector") == nil })
        try await screen.settle(500)

        // Leaving focus mode keeps the chat.
        try await screen.press(".", code: 47, .command)
        #expect(await screen.becomes { screen.find("Enter focus mode") != nil })
        #expect(screen.find("Message to the tutor") != nil)
        try await screen.settle(500)
        try await screen.press(".", code: 47, .command)
        #expect(await screen.becomes { screen.find("Enter focus mode") == nil })
        #expect(screen.find("Message to the tutor") != nil)
        try await screen.settle(500)

        try await screen.press("j", code: 38, .command)
        #expect(await screen.becomes { screen.find("Enter focus mode") != nil && screen.find("Message to the tutor") == nil })
        #expect((screen.find("Hide inspector") != nil) == isInspectorOpen)
    }

    /// Asked for while the panels still slide, it closes once they've stopped.
    @Test func itCanBeClosedAsItOpens() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        try await screen.press("j", code: 38, .command)
        #expect(await screen.becomes { screen.find("Message to the tutor") == nil && screen.find("Enter focus mode") != nil })
    }

    /// Drags the card by its title, and lets go unless it's told not to. `pause` is between two moves: a slow drag isn't a throw.
    private func dragCard(_ title: String, by width: CGFloat, on screen: StudyScreen, pause: Int = 30, letsGo: Bool = true) async throws {
        let frame = screen.window.convertFromScreen(try #require(screen.find(title)).frame)
        let start = CGPoint(x: frame.midX, y: screen.window.contentView!.frame.height - frame.midY)
        try await screen.mouse(.leftMouseDown, at: start)
        for step in 1...8 {
            try await screen.mouse(.leftMouseDragged, at: CGPoint(x: start.x + width * CGFloat(step) / 8, y: start.y))
            try await screen.settle(pause)
        }
        if letsGo { try await screen.mouse(.leftMouseUp, at: CGPoint(x: start.x + width, y: start.y)) }
    }

    /// A card that's pushed into the chat bounces off, and leaves a question about itself in the box.
    @Test func aCardThrownAtTheChatAsksAboutItself() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(.says("Think of the edges.")), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        let title = "How long does BFS take?", card = try #require(screen.session.activeID)
        try await screen.press("j", code: 38, .command)
        try await screen.settle(800)
        let home = try #require(screen.find(title)).frame

        // Held against the chat, it goes in only a little, and nothing is asked yet.
        try await dragCard(title, by: 220, on: screen, letsGo: false)
        try await screen.settle(300)
        let held = try #require(screen.find(title)).frame.midX - home.midX
        #expect(held > 36 && held < 90, "\(held)")
        #expect(kit.tutor.conversation.draft.isEmpty)
        _ = try Snapshot.draw(screen.window, name: "throw-held")
        try await screen.mouse(.leftMouseUp, at: CGPoint(x: 640, y: 450))
        #expect(await screen.becomes { kit.tutor.conversation.draft == "Give me a hint" })
        #expect(kit.tutor.conversation.chat.cardID == card && kit.server.requests.isEmpty)
        #expect(await screen.becomes { screen.window.firstResponder is Composer.Field })
        try await screen.settle(1200)
        #expect(abs(try #require(screen.find(title)).frame.midX - home.midX) < 1)

        // Once the answer has been up for long enough to be read, it asks something else.
        try await screen.click("Show answer")
        try await screen.settle(Int(StudySession.timeToSee * 1000) + 300)
        try await dragCard("O(n + m)", by: 220, on: screen)
        #expect(await screen.becomes { kit.tutor.conversation.draft == "Explain this card" })
        try await screen.settle(1200)

        // The box has the keyboard, so it can be sent at once.
        try await screen.press("\r", code: 36, .command)
        #expect(await screen.becomes { kit.answers == ["Think of the edges."] })
    }

    /// Only a card that gets to the chat asks, and nothing that was written is lost.
    @Test func aCardThatIsOnlyMovedAsksNothing() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        let title = "How long does BFS take?"
        // With the chat closed, there's nothing to hit.
        try await dragCard(title, by: 300, on: screen)
        try await screen.settle(900)
        #expect(kit.tutor.conversation.draft.isEmpty && screen.find("Message to the tutor") == nil)

        try await screen.press("j", code: 38, .command)
        try await screen.settle(800)
        for width in [30.0, -200] {
            try await dragCard(title, by: width, on: screen)
            try await screen.settle(900)
            #expect(kit.tutor.conversation.draft.isEmpty, "\(width)")
        }
        kit.tutor.conversation.draft = "Is it the same as DFS?"
        try await dragCard(title, by: 220, on: screen)
        #expect(await screen.becomes { screen.window.firstResponder is Composer.Field })
        #expect(kit.tutor.conversation.draft == "Is it the same as DFS?")
    }

    /// A message that's sent flies out of the box to its place, and comes to rest there, in an empty chat and in a full one.
    @Test(arguments: [false, true]) func aSentMessageFliesToItsPlace(isFull: Bool) async throws {
        defer { window.close() }
        let (store, deck) = library(), long = String(repeating: "It looks at every edge twice, once from each end. ", count: 40)
        let kit = try TutorKit(FakeGemini(.says(isFull ? long : "Yes."), .says("No.", pause: .milliseconds(300))), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        try await screen.settle(700)
        if isFull {
            await kit.ask("Why is that?")
            try await screen.settle(400)
        }
        /// How far down the window a text in the chat is, as it's drawn.
        func y(of text: String) throws -> CGFloat? {
            let content = try #require(screen.window.contentView)
            return views(ChatText.ChatTextView.self, in: content).first { $0.string.hasPrefix(text) }.map { $0.convert($0.bounds, to: content).minY }
        }
        try await type("Is it fast?", on: screen)
        let before = try y(of: "It looks at")
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: screen.window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        if !screen.window.performKeyEquivalent(with: event) { screen.window.sendEvent(event) }
        var path: [CGFloat] = [], older: [CGFloat] = []
        for _ in 0..<40 {
            try await screen.settle(8)
            if let y = try y(of: "Is it fast?") { path.append(y) }
            if let y = try y(of: "It looks at") { older.append(y) }
        }
        await kit.settle()
        try await screen.settle(1600)
        #expect(kit.tutor.conversation.draft.isEmpty)
        // It starts in the box, which is at the bottom, and ends above it.
        let end = try #require(try y(of: "Is it fast?"))
        #expect(try #require(path.first) > 740 && path.contains { $0 < 790 && $0 > end + 20 } && abs(try #require(path.last) - end) < 8, "\(path) \(end)")
        #expect(path.allSatisfy { $0 > end - 12 })
        if isFull {
            // What was there is pushed up from where it was, and doesn't jump.
            let before = try #require(before), rest = try #require(older.last), first = try #require(older.first)
            #expect(before > rest + 60 && first > rest + (before - rest) * 0.6, "\(before) \(older)")
            #expect(zip(older, older.dropFirst()).contains { $0 < before - 10 && $0 > rest + 10 && $1 < $0 }, "\(before) \(older)")
        }
    }

    /// The letters of what the tutor says to a right answer hop. Nothing happens to the card.
    @Test func theLettersHopAfterARightAnswer() async throws {
        defer { window.close() }
        let (store, deck) = library(), topic = store.topic(named: "big O"), server = FakeGemini(.says("What does big O mean?"))
        let kit = try TutorKit(server, store: store), screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        let title = "How long does BFS take?", content = screen.window.contentView!
        try await screen.press("j", code: 38, .command)
        try await screen.settle(700)
        await kit.ask("Hi")
        let home = try #require(screen.find(title)).frame
        /// What was said and the tutor's answer to it. The answer gets another view once it's all there, so they're always looked up.
        func pair(_ grade: String) throws -> (said: ChatText.ChatTextView, answer: ChatText.ChatTextView) {
            (
                try #require(views(ChatText.SaidView.self, in: content).first { $0.string == "An upper bound, \(grade)" }),
                try #require(views(ChatText.AnswerView.self, in: content).first { $0.string == "Go on, \(grade)." })
            )
        }
        func answer(_ grade: String) async throws -> (said: ChatText.ChatTextView, answer: ChatText.ChatTextView) {
            server.add(.calls(("record_topic_result", MemoryTools.json(["topic_id": .string(topic.id.uuidString), "result": .string(grade), "question": "What is it?"]))))
            server.add(.says("Go on, \(grade)."))
            await kit.ask("An upper bound, \(grade)")
            try await screen.settle(200)
            return try pair(grade)
        }
        let wrong = try await answer("wrong")
        #expect(wrong.answer.hop == nil)
        let hop = try #require(try await answer("right").answer.hop)
        #expect(await screen.becomes { hop.isOver(at: CACurrentMediaTime(), letters: "Go on, right.".count) })
        // The message itself has to have landed.
        try await screen.settle(900)
        let right = try pair("right"), before = try pair("wrong")
        // The room for hopping doesn't move anything.
        #expect(right.answer.textContainerInset.height == LetterHop.room && abs(right.answer.frame.height - before.answer.frame.height - 2 * LetterHop.room) < 1)
        let gaps = [before, right].map { pair in
            let said = pair.said.convert(pair.said.bounds, to: nil), answer = pair.answer.convert(pair.answer.bounds, to: nil)
            return said.minY - answer.maxY + pair.answer.textContainerInset.height
        }
        #expect(abs(gaps[0] - gaps[1]) < 1, "\(gaps)")
        #expect(screen.find(title)?.frame == home)
        // The next message is one of its own, and what was said before doesn't hop again.
        let next = try await answer("partly")
        #expect(next.answer.hop == nil)
    }

    /// What is drawn while the tutor thinks turns into the answer, and leaves it as any other.
    @Test func theThinkingTurnsIntoTheAnswer() async throws {
        defer { window.close() }
        let (store, deck) = library(), server = FakeGemini(), kit = try TutorKit(server, store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor), content = screen.window.contentView!
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        try await screen.settle(700)
        #expect(views(PaintLayer.PaintView.self, in: content).isEmpty)
        server.add(.says("It visits every vertex once, ", "and every edge twice.", pause: .milliseconds(150)))
        kit.tutor.conversation.draft = "How long does it take?"
        kit.tutor.conversation.send(hasSeenAnswer: false)
        #expect(await screen.becomes { screen.find("The tutor is thinking") != nil && views(PaintLayer.PaintView.self, in: content).count == 1 })
        #expect(await screen.becomes { views(ChatText.AnswerView.self, in: content).first?.paint != nil })
        #expect(screen.find("The tutor is thinking") == nil && views(PaintLayer.PaintView.self, in: content).count == 1)
        let height = try #require(views(ChatText.AnswerView.self, in: content).first).frame.height
        #expect(await screen.becomes { views(PaintLayer.PaintView.self, in: content).isEmpty })
        let answer = try #require(views(ChatText.AnswerView.self, in: content).first)
        #expect(answer.paint == nil && answer.string == "It visits every vertex once, and every edge twice." && answer.frame.height == height)
    }

    /// It's only for trying it out.
    @Test func holdingControlShowsAButtonForTheRightAnswer() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(.says("What does big O mean?")), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        func hold(_ isHeld: Bool) throws {
            NSApp.postEvent(try #require(NSEvent.keyEvent(
                with: .flagsChanged, location: .zero, modifierFlags: isHeld ? .control : [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: screen.window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 59
            )), atStart: false)
        }
        try await screen.press("j", code: 38, .command)
        try await screen.settle(700)
        // There's no answer to hop yet.
        try hold(true)
        try await screen.settle(400)
        #expect(screen.find("Right answer") == nil)
        try hold(false)
        await kit.ask("Hi")
        let saved = store.library, chat = kit.tutor.conversation.chat
        try hold(true)
        #expect(await screen.becomes { screen.find("Right answer") != nil })
        try await screen.settle(1400)
        let button = screen.window.convertFromScreen(try #require(screen.find("Right answer")).frame)
        let point = CGPoint(x: button.midX, y: screen.window.contentView!.frame.height - button.midY)
        var hops: [LetterHop] = []
        // As often as it's clicked, and however macOS passes on a click with Control held.
        for (down, up) in [(NSEvent.EventType.leftMouseDown, NSEvent.EventType.leftMouseUp), (.rightMouseDown, .rightMouseUp), (.leftMouseDown, .leftMouseUp)] {
            try await screen.mouse(down, at: point, .control)
            try await screen.mouse(up, at: point, .control)
            #expect(await screen.becomes { views(ChatText.AnswerView.self, in: screen.window.contentView!).contains { $0.hop != nil && $0.hop !== hops.last } })
            hops.append(try #require(views(ChatText.AnswerView.self, in: screen.window.contentView!).compactMap(\.hop).first))
        }
        try hold(false)
        #expect(await screen.becomes { screen.find("Right answer") == nil })
        #expect(store.library == saved && kit.tutor.conversation.chat == chat)
    }

    /// What's attached is always in sight, and is changed from the `/` menu or taken off with its cross.
    @Test func theContextIsInTheBox() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(.says("Hi.")), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        let chat = { kit.tutor.conversation }
        try await screen.press("j", code: 38, .command)
        #expect(await screen.becomes { screen.find("Context: How long does BFS take?") != nil && screen.window.firstResponder is Composer.Field })
        try await screen.settle(600)
        try await type("so /deck", on: screen)
        #expect(chat().draft == "so /deck")
        try await screen.press("\r", code: 36)
        #expect(await screen.becomes { screen.find("Context: Graphs (2 cards)") != nil })
        #expect(chat().chat.context == .deck(deck) && chat().draft == "so ")
        let first = chat().id

        // It stays as another card comes up, and after it's been closed.
        screen.session.select(screen.session.queue[1])
        try await screen.settle(600)
        #expect(chat().id == first && screen.find("Context: Graphs (2 cards)") != nil)
        for _ in 0..<2 {
            try await screen.press("j", code: 38, .command)
            try await screen.settle(700)
        }
        #expect(chat().id == first && screen.find("Context: Graphs (2 cards)") != nil)

        // Once something has been said, a new chat starts without it. What's been typed comes along.
        await kit.ask("Hi")
        try await screen.settle(400)
        try await type("but why", on: screen)
        try await screen.click("Remove context")
        #expect(await screen.becomes { chat().id != first && screen.find("Remove context") == nil })
        #expect(chat().chat.context == .none && chat().draft == "but why" && store.chats[first]?.messages.count == 2)
        // And it's typed on.
        try await type("?", on: screen)
        #expect(await screen.becomes { chat().draft == "but why?" })
    }

    /// Going back to a deck's chat brings the last one along as a second chip, until the next message has taken it.
    @Test func theLastChatIsASecondChip() async throws {
        defer { window.close() }
        let (store, deck) = library(), server = FakeGemini(.says("Deck."), .says("Card."), .says("Right.")), kit = try TutorKit(server, store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        let card = try #require(screen.session.activeID), chip = "From the chat: How long does BFS take?"
        store.setPrerequisites([], of: card)
        try await screen.press("j", code: 38, .command)
        try await screen.settle(700)
        #expect(screen.find("New chat") != nil)
        kit.tutor.attach(.deck(deck))
        await kit.ask("Quiz me")
        #expect(await screen.becomes { screen.find("Graphs") != nil })
        kit.tutor.attach(.card(card))
        kit.tutor.conversation.leaveCarried()
        await kit.ask("Hi")
        kit.tutor.attach(.deck(deck))
        #expect(await screen.becomes { screen.find("Context: Graphs (2 cards)") != nil && screen.find(chip) != nil })
        try await screen.click("Leave out the last chat")
        #expect(await screen.becomes { screen.find(chip) == nil && screen.find("Context: Graphs (2 cards)") != nil })

        kit.tutor.attach(.card(card))
        kit.tutor.attach(.deck(deck))
        #expect(await screen.becomes { screen.find(chip) != nil })
        server.addForm(.says(#"{"summary":"They said hi."}"#, pause: .milliseconds(60)))
        kit.tutor.conversation.draft = "Go on"
        kit.tutor.conversation.send(hasSeenAnswer: false)
        #expect(await screen.becomes { screen.find("Summing up the last chat") != nil })
        #expect(screen.find(chip) == nil)
        await kit.settle()
        #expect(kit.answers.last == "Right." && screen.find(chip) == nil)
    }

    @Test func aCardThrownAtAnotherChatIsAttached() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(.says("Hi.")), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        let title = "How long does BFS take?", card = try #require(screen.session.activeID)
        try await screen.press("j", code: 38, .command)
        try await screen.settle(800)
        try await screen.click("Remove context")
        #expect(kit.tutor.conversation.chat.context == .none)
        try await dragCard(title, by: 220, on: screen)
        #expect(await screen.becomes { kit.tutor.conversation.chat.context == .card(card) && screen.find("Context: \(title)") != nil })
        #expect(kit.tutor.conversation.draft == "Give me a hint")
    }

    @Test func exitFocusIsBesideTheChat() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor, hovers: true)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        try await screen.settle(700)
        // It only shows with the pointer near the top.
        try await screen.hover(at: CGPoint(x: 500, y: 70))
        #expect(await screen.becomes { screen.find("Exit focus") != nil })
        let button = try #require(screen.find("Exit focus")).frame, menu = try #require(screen.find("Earlier chats")).frame
        #expect(button.maxX < menu.minX && button.maxX > menu.minX - 60 && abs(button.midY - menu.midY) < 24)
    }

    /// The buttons in a row of the queue end where the New tag does, on the line with the percentage.
    @Test func theQueuesButtonsLineUp() async throws {
        defer { window.close() }
        let (store, deck) = library(), screen = try await StudyScreen(store: store, deck: deck, hovers: true)
        defer { screen.window.close() }
        let first = "How long does BFS take?"
        /// Checks the row under the pointer, whose own frame is the space around both of its lines.
        func check(_ button: String, _ row: CGRect) throws {
            let frame = try #require(screen.find(button)).frame
            #expect(abs(frame.maxX - (row.maxX - Spacing.md)) < 1 || button == "Undo rating", "\(button)")
            #expect(abs(frame.midY - (row.minY + Spacing.md + TextStyle.bodySmall.lineHeight / 2)) < 1, "\(button)")
        }
        func row(at y: CGFloat) throws -> CGRect {
            try #require(screen.rows.first { $0.contains(screen.window.convertPoint(toScreen: CGPoint(x: 100, y: 900 - y))) })
        }
        // A new card, then one that's been rated, which has no tag and can have its rating undone.
        try await screen.hover(at: CGPoint(x: 100, y: 200))
        #expect(await screen.becomes { screen.find("Show prerequisites") != nil })
        try await screen.settle(400)
        try check("Show prerequisites", try row(at: 200))
        _ = try Snapshot.draw(screen.window, name: "queue-new")
        #expect(screen.find("Undo rating") == nil && screen.find(first) != nil)
        try await screen.press(" ", code: 49)
        try await screen.settle(700)
        try await screen.press("j")
        try await screen.settle(700)
        try await screen.hover(at: CGPoint(x: 100, y: 205))
        #expect(await screen.becomes { screen.find("Undo rating") != nil })
        try await screen.settle(400)
        for button in ["Undo rating", "Show prerequisites"] { try check(button, try row(at: 205)) }
        _ = try Snapshot.draw(screen.window, name: "queue-undo")
    }

    @Test func theChatIsWide() {
        // The app's own window in focus mode, and the smallest one.
        let wide = TutorLayout(stage: CGRect(x: 0, y: 0, width: 1440, height: 960), isOpen: true)
        #expect(wide.panel(below: 12).width > 560 && wide.card.width >= StudyView.cardWidth)
        let narrow = TutorLayout(stage: CGRect(x: 0, y: 0, width: 1080, height: 720), isOpen: true)
        #expect(narrow.panel(below: 12).width > 430 && narrow.card.maxX <= narrow.panel(below: 12).minX)
    }

    private func views<View: NSView>(_ type: View.Type, in view: NSView) -> [View] {
        (view as? View).map { [$0] } ?? view.subviews.flatMap { views(type, in: $0) }
    }

    @Test func aSelectedPartCanBeAskedAbout() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(.says("BFS takes $O(n + m)$ time."), .says("Each edge is looked at twice.")), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        await kit.ask("How long?", hasSeenAnswer: true)
        #expect(await screen.becomes { !views(ChatText.AnswerView.self, in: screen.window.contentView!).isEmpty })
        #expect(screen.find("Ask about the selected part") == nil)
        // The finished answer takes the place of the one that was being written.
        try await screen.settle(400)
        let answer = try #require(views(ChatText.AnswerView.self, in: screen.window.contentView!).first)
        answer.setSelectedRange(NSRange(location: 4, length: answer.string.utf16.count - 4))
        try await screen.click("Ask about the selected part")
        #expect(kit.tutor.conversation.draftQuote == "takes $O(n + m)$ time.")
        try await type("why", on: screen)
        try await screen.press("\r", code: 36, .command)
        #expect(await screen.becomes { kit.answers.count == 2 })
        #expect(kit.server.requests.last?.said.last == "About this part of your answer:\n> takes $O(n + m)$ time.\n\nwhy")
    }

    @Test func aPictureCanBePasted() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(), store: store), board = NSPasteboard(name: .init(UUID().uuidString))
        defer { board.releaseGlobally() }
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        try await screen.settle(400)
        let field = try #require(screen.window.firstResponder as? Composer.Field)
        field.board = board
        board.clearContents()
        board.setData(TestImage.data(60, 30), forType: .png)
        field.paste(nil)
        #expect(kit.tutor.conversation.draftPictures.map(\.width) == [60] && kit.tutor.conversation.canSend)
        // Text goes in as text, without its styles.
        board.clearContents()
        board.setString("d - t = 1", forType: .string)
        field.paste(nil)
        #expect(await screen.becomes { kit.tutor.conversation.draft == "d - t = 1" })
        try await screen.click("Remove picture")
        #expect(kit.tutor.conversation.draftPictures.isEmpty)
    }

    @Test func aSlashOpensTheMenu() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(), store: store)
        kit.tutor.spending.add(1.37, on: kit.clock.now)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        try await screen.settle(400)
        // In a word it's only a letter.
        try await type("and/or", on: screen)
        #expect(screen.find("Commands") == nil)
        try await type(" /", on: screen)
        #expect(await screen.becomes { ["Usage", "File", "Thinking", "Google"].allSatisfy { screen.find($0) != nil } })
        #expect(screen.find("Gemini 4 Neon") == nil)

        // Return takes the command, and doesn't send.
        try await type("neo", on: screen)
        #expect(await screen.becomes { screen.find("Usage") == nil })
        try await screen.press("\r", code: 36)
        #expect(await screen.becomes { screen.find("Commands") == nil })
        #expect(kit.tutor.conversation.chat.model == "gemini-4-neon" && kit.tutor.conversation.draft == "and/or " && kit.server.requests.isEmpty)

        // Nothing matches, so it goes away, and it's back once that's deleted.
        try await type("/x", on: screen)
        #expect(await screen.becomes { screen.find("Commands") == nil })
        try await screen.press("\u{7F}", code: 51)
        #expect(await screen.becomes { screen.find("Commands") != nil })
        // Down to File and back up to Usage.
        for (key, code) in [("\u{F701}", 125), ("\u{F700}", 126)] as [(String, UInt16)] { try await screen.press(key, code: code) }
        try await screen.press("\r", code: 36)
        #expect(await screen.becomes { screen.count("$1.37 used") == 1 && screen.find("Commands") == nil })
        #expect(kit.tutor.conversation.draft == "and/or ")

        try await screen.click("Close usage")
        #expect(await screen.becomes { screen.find("Close usage") == nil })

        // The pointer does it too, and the keyboard stays where it was.
        try await type("/", on: screen)
        try await screen.click("Google")
        try await screen.click("Gemini 4 Carbon")
        #expect(kit.tutor.conversation.chat.model == "gemini-4-carbon" && kit.tutor.conversation.draft == "and/or ")
        #expect(screen.window.firstResponder is Composer.Field)
        try await type("/us", on: screen)
        try await screen.click("Usage")
        try await screen.click("Close usage")
        #expect(await screen.becomes { screen.find("Close usage") == nil && screen.find("Message to the tutor") != nil })
    }

    /// Each company and the thinking levels have a list behind an arrow, and the keyboard goes in and out of it.
    @Test func theMenusListsOpenAndCloseWithTheKeyboard() async throws {
        defer { window.close() }
        let (store, deck) = library(), claude = FakeClaude(), kit = try TutorKit(FakeGemini(), store: store, claude: claude.code)
        claude.models = ["opus": "claude-opus-5-6", "sonnet": "claude-sonnet-5-6"]
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        let (up, down, left, right) = (("\u{F700}", UInt16(126)), ("\u{F701}", UInt16(125)), ("\u{F702}", UInt16(123)), ("\u{F703}", UInt16(124)))
        func press(_ keys: (String, UInt16)...) async throws { for key in keys { try await screen.press(key.0, code: key.1) } }
        let enter = ("\r", UInt16(36))
        try await screen.press("j", code: 38, .command)
        #expect(await screen.becomes { kit.tutor.name(of: .opus) == "Claude Opus 5.6" })
        try await screen.settle(400)
        try await type("/", on: screen)
        #expect(await screen.becomes { ["Usage", "File", "Context", "Thinking", "Anthropic", "Google"].allSatisfy { screen.find($0) != nil } })

        // Right opens Anthropic's, Left goes back, and it's still on Anthropic.
        try await press(down, down, down, down, right)
        #expect(await screen.becomes { screen.find("Claude Opus 5.6") != nil && screen.find("Claude Sonnet 5.6") != nil && screen.find("Usage") == nil })
        try await press(left)
        #expect(await screen.becomes { screen.find("Usage") != nil && screen.find("Claude Opus 5.6") == nil })
        // Return opens it too. It starts on the one in use, which is Sonnet, or goes back from the first row.
        try await press(enter)
        #expect(await screen.becomes { screen.find("Claude Opus 5.6") != nil })
        try await press(up, enter)
        #expect(await screen.becomes { screen.find("Usage") != nil })
        try await press(enter, down, enter)
        #expect(await screen.becomes { screen.find("Commands") == nil })
        #expect(kit.tutor.conversation.model == .opus && kit.tutor.conversation.draft.isEmpty && claude.requests.isEmpty)
        #expect(screen.find("Claude Opus 5.6 · Claude plan") != nil && screen.find("Medium") != nil)

        // The thinking level, from its list and by its name.
        try await type("/", on: screen)
        try await press(down, down, down, enter, down, enter)
        #expect(await screen.becomes { kit.tutor.conversation.level == .high && screen.find("High") != nil })
        try await type("/max", on: screen)
        try await press(enter)
        #expect(await screen.becomes { kit.tutor.conversation.level == .max && kit.tutor.conversation.draft.isEmpty })

        // A model by its name, from the menu or from another's list.
        try await type("/", on: screen)
        try await press(down, down, down, down, enter)
        try await type("neo", on: screen)
        try await press(enter)
        #expect(await screen.becomes { kit.tutor.conversation.model == .neon && kit.tutor.conversation.draft.isEmpty })
        #expect(kit.tutor.conversation.level == .xhigh)

        // The context's list starts on the one in use, which has the tick.
        try await type("/", on: screen)
        try await press(down, down, right)
        #expect(await screen.becomes { ["This card", "This deck", "All decks", "No context", "In use"].allSatisfy { screen.count($0) > 0 } && screen.find("Usage") == nil })
        try await press(down, down, enter)
        #expect(await screen.becomes { screen.find("Context: All decks") != nil && kit.tutor.conversation.chat.context == .allDecks && kit.tutor.conversation.draft.isEmpty })
    }

    @Test func returnStartsALineAndCommandReturnSends() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(.says("Yes.")), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        try await screen.settle(400)
        try await type("a", on: screen)
        try await screen.press("\r", code: 36)
        try await type("b", on: screen)
        #expect(kit.tutor.conversation.draft == "a\nb" && kit.server.requests.isEmpty)
        try await screen.press("\r", code: 36, .command)
        #expect(await screen.becomes { kit.answers == ["Yes."] })
        #expect(kit.tutor.conversation.chat.messages.first?.text == "a\nb" && kit.tutor.conversation.draft.isEmpty)
    }

    /// The learner's own message is in a bubble that's as wide as what's in it, and set like the answers.
    @Test func myMessagesHaveCodeAndEquations() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(.says("Yes, `heapq` takes $O(\\log n)$.")), store: store)
        store.setStyle(CardStyle(typeface: .sans), forDeck: deck)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        await kit.ask("Is `heapq` $O(\\log n)$?")
        #expect(await screen.becomes { !views(ChatText.AnswerView.self, in: screen.window.contentView!).isEmpty })
        try await screen.settle(400)
        let mine = try #require(views(ChatText.SaidView.self, in: screen.window.contentView!).first)
        let answer = try #require(views(ChatText.AnswerView.self, in: screen.window.contentView!).first)
        #expect(mine.frame.width < 220 && mine.frame.width > 80 && mine.frame.height < 40, Comment(rawValue: "\(mine.frame)"))
        for text in [mine, answer].compactMap(\.textStorage) {
            let all = NSRange(location: 0, length: text.length)
            var pills = 0, equations = 0
            text.enumerateAttribute(ChatTypeset.pill, in: all) { value, _, _ in if value != nil { pills += 1 } }
            text.enumerateAttribute(ChatTypeset.latex, in: all) { value, _, _ in if value != nil { equations += 1 } }
            #expect(pills >= 1 && equations == 1)
        }
        // They're the size and the typeface of the card, also as the deck's changes.
        func font(_ view: NSTextView) -> NSFont? { view.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont }
        let field = try #require(views(Composer.Field.self, in: screen.window.contentView!).first)
        for face in [Typeface.sans, .serif] {
            store.setStyle(CardStyle(typeface: face), forDeck: deck)
            let expected = PageStyle.style(.body, face).nsFont
            #expect(await screen.becomes { font(mine) == expected && font(answer) == expected && field.font == expected }, "\(face)")
        }
    }

    /// Anywhere on the box, and not only on its first line.
    @Test func aClickOnTheBoxStartsWriting() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        try await screen.settle(700)
        try await screen.click(at: CGPoint(x: 400, y: 860))
        #expect(await screen.becomes { !(screen.window.firstResponder is Composer.Field) })
        let send = screen.window.convertFromScreen(try #require(screen.find("Send")).frame)
        try await screen.click(at: CGPoint(x: send.minX - 25, y: screen.window.contentView!.frame.height - send.midY))
        #expect(await screen.becomes { screen.window.firstResponder is Composer.Field })
    }

    /// The dock and the card move over, so the chat covers neither.
    @Test func theCardMakesRoom() async throws {
        defer { window.close() }
        let (store, deck) = library(), kit = try TutorKit(FakeGemini(), store: store)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        let before = try #require(screen.find("Show answer")).frame.midX
        try await screen.press("j", code: 38, .command)
        try await screen.settle(700)
        let chat = try #require(screen.find("Message to the tutor")).frame, dock = try #require(screen.find("Show answer")).frame
        #expect(dock.midX < before - 100 && dock.maxX < chat.minX)
        #expect(try #require(screen.find("How long does BFS take?")).frame.maxX < chat.minX)
    }

    /// The dock moves over to where the painting's credit is, so that goes away while the chat is open.
    @Test func thePaintingsCreditMakesWayForTheChat() async throws {
        defer { window.close() }
        // Already on the disk, so it isn't downloaded.
        let name = UUID().uuidString, folder = URL.cachesDirectory.appending(path: "Paintings"), painting = folder.appending(path: "\(name).jpg")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try TestImage.data(60, 40).write(to: painting)
        defer { try? FileManager.default.removeItem(at: painting) }
        let library = Library(decks: [Deck(title: "Graphs", cards: [Card(name: "BFS", question: "Q", answer: "A", mastery: Mastery(level: 4), dueOn: .distantPast)])], folders: [])
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString)/library.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try JSONEncoder().encode(library).write(to: file)
        let store = LibraryStore(fileURL: file), deck = try #require(store.decks.first).id
        store.setPainting(Artwork(id: 7, imageID: name, title: "Haystacks", artistTitle: "Claude Monet"), forDeck: deck)

        let kit = try TutorKit(FakeGemini(), store: store), screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        #expect(await screen.becomes { screen.find("Haystacks") != nil })
        try await screen.press("j", code: 38, .command)
        #expect(await screen.becomes { screen.find("Haystacks") == nil && screen.find(" — Claude Monet") == nil })
        try await screen.settle(400)
        try await screen.click("Close")
        #expect(await screen.becomes { screen.find("Haystacks") != nil })
    }

    @Test func withoutATutorThereIsNoButton() async throws {
        defer { window.close() }
        let screen = try await StudyScreen()
        defer { screen.window.close() }
        #expect(screen.find("Ask the tutor") == nil)
    }

    /// What a right-click at a point offers.
    private func menu(at point: CGPoint, on screen: StudyScreen) throws -> NSMenu? {
        let frame = try #require(screen.window.contentView?.superview), place = CGPoint(x: point.x, y: frame.bounds.height - point.y)
        let event = try #require(NSEvent.mouseEvent(
            with: .rightMouseDown, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: screen.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
        var view = frame.hitTest(place)
        while let here = view {
            if let menu = here.menu(for: event) {
                menu.delegate?.menuNeedsUpdate?(menu)
                return menu
            }
            view = here.superview
        }
        return nil
    }

    @Test func aRightClickOnACardShowsItsProperties() async throws {
        defer { window.close() }
        let store = LibraryStore(fileURL: nil), deck = store.createDeck("Graphs").id
        _ = store.addCards(["How long does BFS take?", "What is a tree?"].map { CardText(front: [Block(.title, $0)], back: [Block(.title, "A")]) }, toDeck: deck)
        let screen = try await StudyScreen(store: store, deck: deck)
        defer { screen.window.close() }
        // The card on the stage, then the second one in the queue.
        for (point, title) in [(CGPoint(x: 700, y: 450), "How long does BFS take?"), (CGPoint(x: 100, y: 200), "What is a tree?")] {
            let menu = try #require(try menu(at: point, on: screen))
            #expect(menu.items.map(\.title) == ["Properties"])
            menu.performActionForItem(at: 0)
            #expect(await screen.becomes { screen.window.attachedSheet?.control("Prerequisites") != nil })
            let sheet = try #require(screen.window.attachedSheet)
            #expect(sheet.control(title) != nil && sheet.control("The tutor works these out") != nil)
            let escape = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: sheet.windowNumber,
                context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53
            ))
            if !sheet.performKeyEquivalent(with: escape) { sheet.sendEvent(escape) }
            #expect(await screen.becomes { screen.window.attachedSheet == nil })
            try await screen.settle(300)
        }
        // On the stage it's gone while the card is written on, where the text has a menu of its own.
        try await screen.press("e", code: 14, .command)
        try await screen.settle(300)
        #expect(try menu(at: CGPoint(x: 700, y: 450), on: screen)?.items.contains { $0.title == "Properties" } != true)
    }
}
