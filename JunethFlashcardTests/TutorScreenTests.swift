import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

extension StudyScreenTests {
    /// Uses the tutor's chat on the study screen.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct TutorChats {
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

        /// The dock and the card move over, so the chat covers neither.
        @Test func theCardMakesRoom() async throws {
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

        @Test func withoutATutorThereIsNoButton() async throws {
            let screen = try await StudyScreen()
            defer { screen.window.close() }
            #expect(screen.find("Ask the tutor") == nil)
        }
    }
}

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
