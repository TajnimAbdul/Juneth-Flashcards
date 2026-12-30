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
        TutorPanel(tutor: kit.tutor, look: look, isWriting: .constant(false), hasSeenAnswer: { false }, openSettings: {}, close: {})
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
            TutorPanel(tutor: kit.tutor, look: look, isWriting: .constant(false), hasSeenAnswer: { false }, openSettings: {}, close: {}, isListShown: isListShown)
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
            let view = TutorPanel(tutor: kit.tutor, look: look, isWriting: .constant(false), hasSeenAnswer: { false }, openSettings: {}, close: {}, isUsageShown: true)
                .padding(12).background(look.back.mixed(with: look.ink, 0.12).color())
            #expect(try await Snapshot.draw(view, CGSize(width: 440, height: 620), scheme, name: name).colors > 8)
        }
    }

    @Test(arguments: [ColorScheme.light, .dark]) func theSettings(scheme: ColorScheme) async throws {
        let (kit, _) = try kit()
        kit.tutor.spending.add(1.37, on: .now)
        kit.settings.set(5.0, forKey: TutorSpending.limitKey)
        let view = SettingsView(key: kit.key, isStudying: false).environment(kit.store).environment(\.tutor, kit.tutor).defaultAppStorage(kit.settings)
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 680, height: 640), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        FontLibrary.registerBundledFonts()
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: view)
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(500))
        func find(_ view: NSView) -> NSScrollView? { view as? NSScrollView ?? view.subviews.lazy.compactMap(find).first }
        let scroll = try #require(window.contentView.flatMap(find))
        scroll.contentView.scroll(to: CGPoint(x: 0, y: 560))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await Task.sleep(for: .milliseconds(300))
        #expect(try Snapshot.draw(window, name: "settings-\(scheme == .dark ? "dark" : "light")").colors > 4)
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
        try await screen.press("\r", code: 36)
        #expect(await screen.becomes { kit.answers == ["Do you want a hint?"] })
        #expect(kit.server.requests.first?.said.first?.contains("BFS") == true)
        #expect(kit.tutor.conversation.chat.cardID == first && kit.tutor.conversation.draft.isEmpty)

        // A click beside the chat gives the keys back to the card.
        try await screen.click(at: CGPoint(x: 400, y: 860))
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
        try await screen.press("\r", code: 36)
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
        #expect(await screen.becomes { ["Usage", "File", "Gemini Helium", "Gemini Hydrogen", "Gemini Neon", "Gemini Carbon"].allSatisfy { screen.find($0) != nil } })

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

        // Escape closes one thing at a time.
        try await type("/", on: screen)
        #expect(await screen.becomes { screen.find("Commands") != nil })
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.find("Commands") == nil })
        #expect(screen.find("Close usage") != nil && kit.tutor.conversation.draft == "and/or /")
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.find("Close usage") == nil })
        #expect(screen.find("Message to the tutor") != nil)
        try await screen.press("\u{7F}", code: 51)

        // The pointer does it too, and the keyboard stays where it was.
        try await type("/", on: screen)
        try await screen.click("Gemini Carbon")
        #expect(kit.tutor.conversation.chat.model == "gemini-4-carbon" && kit.tutor.conversation.draft == "and/or ")
        #expect(screen.window.firstResponder is Composer.Field)
        try await type("/us", on: screen)
        try await screen.click("Usage")
        try await screen.click("Close usage")
        #expect(await screen.becomes { screen.find("Close usage") == nil && screen.find("Message to the tutor") != nil })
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
