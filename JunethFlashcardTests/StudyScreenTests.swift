import AppKit
import MCP
import SwiftUI
import Testing
@testable import JunethFlashcard

/// Uses the study screen with real clicks and keys. One at a time, as they share the main thread.
@Suite(.serialized)
enum StudyScreenTests {}

extension StudyScreenTests {
    /// Writes on the study screen, where the page is saved while it's being written.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct Autosave {
        @Test func writingIsSavedAfterAPauseWithoutBeingDisturbed() async throws {
            let screen = try await StudyScreen()
            defer { screen.window.close() }
            let id = try #require(screen.session.activeID)
            try await screen.press("e", code: 14, .command)
            #expect(await screen.becomes { screen.store.cardBeingWritten == id })
            try await screen.settle(300)
            for key in ["\r", "h", "i", "\r"] { try await screen.press(key, code: key == "\r" ? 36 : 0) }
            #expect(screen.store.versions(of: id).count == 1)
            #expect(await screen.becomes { screen.store.versions(of: id).count == 2 })
            let lines = try #require(screen.store.card(id)?.front.count)

            // The caret is still on the blank line it was on, and typing goes on there.
            try await screen.press("!")
            try await screen.press("e", code: 14, .command)
            let front = try #require(screen.store.card(id)?.front)
            #expect(front.count == lines)
            #expect(front.dropFirst().prefix(2).map(\.text.string) == ["hi", "!"])
            #expect(screen.store.cardBeingWritten == nil)
            #expect(screen.store.versions(of: id).count == 2)
        }
    }
}

extension StudyScreenTests {
    /// Enlarges an image on the card being studied.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct Enlarging {
        @Test func aClickEnlargesAndEscapeSpaceOrAClickPutsItBack() async throws {
            let store = LibraryStore(fileURL: nil), deck = store.createDeck("Images")
            let picture = try #require(store.pictures.add(TestImage.data(1200, 600)))
            _ = store.addCards([CardText(front: [Block(.title, "What is it?"), .image(picture)], back: [Block(.title, "A")])], toDeck: deck.id)
            let screen = try await StudyScreen(store: store, deck: deck.id)
            defer { screen.window.close() }
            for way in ["escape", "space", "click"] {
                try await screen.click("Image")
                #expect(await screen.becomes { screen.find("Enlarged image") != nil }, "\(way)")
                try await screen.settle(500)
                switch way {
                case "escape": try await screen.press("\u{1B}", code: 53)
                case "space": try await screen.press(" ", code: 49)
                default: try await screen.click(at: CGPoint(x: 20, y: 450))
                }
                #expect(await screen.becomes { screen.find("Enlarged image") == nil }, "\(way)")
                #expect(!screen.session.isFlipped && !screen.hasLeft)
            }
            try await screen.press(" ", code: 49)
            #expect(await screen.becomes { screen.session.isFlipped })
        }

        @Test func whileEditingAClickSelectsInstead() async throws {
            let store = LibraryStore(fileURL: nil), deck = store.createDeck("Images")
            let picture = try #require(store.pictures.add(TestImage.data(1200, 600)))
            _ = store.addCards([CardText(front: [Block(.title, "What is it?"), .image(picture)], back: [Block(.title, "A"), .image(picture)])], toDeck: deck.id)
            let screen = try await StudyScreen(store: store, deck: deck.id)
            defer { screen.window.close() }
            let id = try #require(screen.session.activeID)
            try await screen.press("e", code: 14, .command)
            #expect(await screen.becomes { store.cardBeingWritten == id })
            try await screen.click("Image")
            #expect(store.cardBeingWritten == id && screen.find("Enlarged image") == nil)
            try await screen.click("Large")
            #expect(store.cardBeingWritten == id)
            try await screen.press("e", code: 14, .command)
            #expect(store.card(id)?.front.last?.picture?.size == .large)
        }
    }
}

extension StudyScreenTests {
    /// The capsule under the card, where Show answer and the ratings are both always there.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct Dock {
        @Test func onlyWhatIsShownCanBeUsed() async throws {
            let screen = try await StudyScreen()
            defer { screen.window.close() }
            let id = try #require(screen.session.activeID)
            #expect(screen.find("Good") == nil)
            try await screen.press("l")
            #expect(screen.session.activeID == id)
            // Where Easy will be, just inside the wider capsule.
            let answer = screen.window.convertFromScreen(try #require(screen.find("Show answer")).frame)
            let beside = CGPoint(x: answer.maxX + 50, y: screen.window.contentView!.frame.height - answer.midY)
            try await screen.click(at: beside)
            #expect(screen.session.activeID == id && !screen.session.isFlipped)

            try await screen.click("Show answer")
            #expect(await screen.becomes { screen.session.isFlipped && screen.find("Show answer") == nil })
            try await screen.click("Good")
            #expect(await screen.becomes { screen.session.activeID != id && screen.find("Show answer") != nil && screen.find("Good") == nil })
        }
    }
}

extension StudyScreenTests {
    /// Drags the card on the stage by what's on it.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct MovingTheCard {
        /// How far the card gets from its place, while it's dragged and after it's let go.
        private func reach(from label: String, side: Card.Side = .front) async throws -> (held: CGFloat, letGo: CGFloat) {
            let store = LibraryStore(fileURL: nil), deck = store.createDeck("Videos")
            let video = Block.video(try #require(Video(link: "youtu.be/hWelS7nCObo")))
            _ = store.addCards([CardText(front: [Block(.title, "What is it?"), video], back: [Block(.title, "An answer")])], toDeck: deck.id)
            let screen = try await StudyScreen(store: store, deck: deck.id)
            defer { screen.window.close() }
            if side == .back {
                try await screen.press(" ", code: 49)
                try await screen.settle(700)
            }
            let title = side == .front ? "What is it?" : "An answer"
            #expect(await screen.becomes { screen.find(label) != nil && screen.find(title) != nil })
            try await screen.settle(350)
            let home = try #require(screen.find(title)).frame
            func distance() -> CGFloat { screen.find(title).map { hypot($0.frame.midX - home.midX, $0.frame.midY - home.midY) } ?? 0 }

            let frame = screen.window.convertFromScreen(try #require(screen.find(label)).frame)
            let start = CGPoint(x: frame.midX, y: screen.window.contentView!.frame.height - frame.midY)
            // Ends beside the card.
            let end = CGPoint(x: 1260, y: start.y)
            try await screen.mouse(.leftMouseDown, at: start)
            for step in 1...8 {
                try await screen.mouse(.leftMouseDragged, at: CGPoint(x: start.x + (end.x - start.x) * CGFloat(step) / 8, y: start.y))
            }
            let held = distance()
            try await screen.mouse(.leftMouseUp, at: end)
            var letGo: CGFloat = 0
            for _ in 0..<20 {
                letGo = max(letGo, distance())
                try await screen.settle(15)
            }
            return (held, letGo)
        }

        @Test func theCardFollowsADragOnItsText() async throws {
            #expect(try await reach(from: "What is it?").held > 100)
        }

        /// A button only gives up the mouse once it's let go, when the card would jump to it.
        @Test(arguments: ["Play video", "YouTube", "Open on YouTube"])
        func theCardStaysPutWhenAVideoIsDragged(by part: String) async throws {
            let reach = try await reach(from: part)
            #expect(reach.held < 1 && reach.letGo < 1, "\(reach)")
        }

        @Test func theCardStaysPutWhenAButtonOnItIsDragged() async throws {
            let reach = try await reach(from: "Back to question", side: .back)
            #expect(reach.held < 1 && reach.letGo < 1, "\(reach)")
        }
    }
}

extension StudyScreenTests {
    /// What the study screen does when Claude changes the cards on it.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct ClaudesChanges {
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
            #expect(await screen.becomes { screen.session.queue == [ids[0], ids[2]] && screen.session.activeID == ids[0] })
            call("delete_card", ["card_id": id(ids[0])])
            #expect(await screen.becomes { screen.session.queue == [ids[2]] && screen.session.activeID == ids[2] })
            #expect(!screen.hasLeft)
        }

        @Test func leavesWhenTheDeckIsDeleted() async throws {
            let deck = makeDeck("A"), screen = try await StudyScreen(store: store, deck: deck)
            defer { screen.window.close() }
            call("delete_deck", ["deck_id": id(deck)])
            #expect(await screen.becomes { screen.hasLeft })
            #expect(store.binnedItems.first?.cards.map(\.title) == ["A"])
        }

        @Test func addedCardsJoinTheDeckButNotAReview() async throws {
            let deck = makeDeck("A", "B"), screen = try await StudyScreen(store: store, deck: deck)
            defer { screen.window.close() }
            let first = screen.session.activeID
            call("add_cards", ["deck_id": id(deck), "cards": [["front": [["kind": "title", "text": "C"]]]]])
            #expect(await screen.becomes { screen.session.queue.map { store.card($0)?.title } == ["A", "B", "C"] && screen.session.activeID == first })

            let review = try await StudyScreen(store: store)
            defer { review.window.close() }
            let queue = review.session.queue
            call("add_cards", ["deck_id": id(deck), "cards": [["front": [["kind": "title", "text": "D"]]]]])
            #expect(await review.becomes { review.session.queue == queue })
            // The deck it's drawn from can go, and the review carries on with the rest.
            call("delete_deck", ["deck_id": id(deck)])
            #expect(await review.becomes { !review.hasLeft && review.session.queue.count < queue.count && review.session.queue.allSatisfy { store.card($0) != nil } })
        }

        /// The learner's own new card isn't taken for one of Claude's, which would put it in the queue twice.
        @Test(arguments: [[], ["A"]]) func aCardTheLearnerAddsIsInTheQueueOnce(titles: [String]) async throws {
            let deck = store.createDeck("Studied").id
            _ = store.addCards(titles.map { CardText(front: [Block(.title, $0)], back: [Block(.title, "Answer")]) }, toDeck: deck)
            let screen = try await StudyScreen(store: store, deck: deck)
            defer { screen.window.close() }
            try await screen.click("Add a card to Studied")
            #expect(await screen.becomes { store.cardBeingWritten != nil })
            try await screen.settle(400)
            let ids = try #require(store.deck(deck)).cards.map(\.id)
            #expect(ids.count == titles.count + 1)
            #expect(screen.session.queue == ids && screen.session.allCards == ids)
            #expect(screen.session.activeID == ids.last && screen.session.turn == 0)
        }

        /// It's still in the deck for a moment after it has left the session, and mustn't be put back.
        @Test func aCardTheLearnerDeletesStaysGone() async throws {
            let deck = makeDeck("A", "B"), screen = try await StudyScreen(store: store, deck: deck)
            defer { screen.window.close() }
            let ids = screen.session.queue
            try await screen.click("Show inspector")
            try await screen.click("Delete card")
            #expect(await screen.becomes { store.card(ids[0]) == nil })
            try await screen.settle(400)
            #expect(screen.session.allCards == [ids[1]] && screen.session.queue == [ids[1]])
            #expect(screen.session.activeID == ids[1] && screen.session.turn == 1)
        }

        @Test func aCardComesUpInADeckThatWasEmpty() async throws {
            let deck = store.createDeck("Empty").id, screen = try await StudyScreen(store: store, deck: deck)
            defer { screen.window.close() }
            #expect(screen.session.activeID == nil)
            call("add_cards", ["deck_id": id(deck), "cards": [["front": [["kind": "title", "text": "First"]]]]])
            #expect(await screen.becomes { screen.session.activeID.flatMap(store.card)?.title == "First" })
        }

        @Test func writingOnACardKeepsClaudeOutUntilItsDone() async throws {
            let deck = makeDeck("A"), screen = try await StudyScreen(store: store, deck: deck)
            defer { screen.window.close() }
            let card = try #require(screen.session.activeID.flatMap(store.card))
            let edit = ToolCall(tool: "edit_card", arguments: ["card_id": id(card.id), "revision": .int(card.revision), "front": [["kind": "title", "text": "Claude's"]]])
            try await screen.press("e", code: 14, .command)
            #expect(await screen.becomes { store.cardBeingWritten == card.id })
            #expect(LibraryTools(store: store).run(edit).isError)
            try await screen.press("e", code: 14, .command)
            #expect(await screen.becomes { store.cardBeingWritten == nil })
            #expect(!LibraryTools(store: store).run(edit).isError)
            #expect(store.card(card.id)?.title == "Claude's")
        }
    }
}

extension StudyScreenTests {
    /// Looks through a card's history on the study screen, with real clicks and keys.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct History {
        private let store = LibraryStore(fileURL: nil)
        private let screen: StudyScreen
        private let ids: [Card.ID]

        init() async throws {
            let deck = store.createDeck("Studied").id
            ids = store.addCards(["First", "Other"].map { CardText(front: [Block(.title, $0)], back: [Block(.title, "Answer")]) }, toDeck: deck)
            store.write(CardText(front: [Block(.title, "Second")], back: [Block(.title, "Answer")]), of: ids[0], by: .claude)
            var text = try #require(store.card(ids[0])).text
            text.back = [Block(.title, "Better answer")]
            store.write(text, of: ids[0], by: .claude)
            screen = try await StudyScreen(store: store, deck: deck)
        }

        private func openHistory() async throws {
            try await screen.click("Show inspector")
            try await screen.click("History")
            try await screen.settle(400)
        }

        private var title: String? { store.card(ids[0])?.title }
        private func isPreviewing() -> Bool { screen.find("Restore") != nil }

        @Test func aVersionIsShownAndRestored() async throws {
            defer { screen.window.close() }
            try await openHistory()
            let before = store.card(ids[0])
            try await screen.click("Claude · Both sides")
            #expect(await screen.becomes { isPreviewing() })
            #expect(store.card(ids[0]) == before)
            // Turned over and back.
            try await screen.press(" ")
            #expect(await screen.becomes { screen.session.isFlipped && isPreviewing() })
            try await screen.press(" ")
            try await screen.click("Show answer")
            #expect(await screen.becomes { screen.session.isFlipped && isPreviewing() })
            try await screen.click("Show question")
            #expect(await screen.becomes { !screen.session.isFlipped && isPreviewing() })
            // Nothing else can be done with the card.
            try await screen.press("e", code: 14, .command)
            for key in ["j", ";"] { try await screen.press(key) }
            #expect(store.cardBeingWritten == nil && store.card(ids[0]) == before && screen.session.activeID == ids[0])

            try await screen.click("Restore")
            #expect(await screen.becomes { title == "First" && !isPreviewing() })
            #expect(store.versions(of: ids[0]).first?.restoredFrom != nil)
            // The list is still there, with the new version on top.
            #expect(await screen.becomes { screen.find("Back to Style") != nil && screen.find("Restored from") != nil })
        }

        @Test func itOpensOnTheSideThatChangedAndCancelsBack() async throws {
            defer { screen.window.close() }
            try await openHistory()
            try await screen.click("Claude · Answer")
            #expect(await screen.becomes { screen.session.isFlipped && isPreviewing() })
            // It's what the card says now, so there's nothing to restore.
            #expect(screen.find("Restore")?.isEnabled == false)
            try await screen.click("Claude · Question")
            #expect(await screen.becomes { !screen.session.isFlipped && isPreviewing() })
            #expect(screen.find("Restore")?.isEnabled == true)
            try await screen.click("Cancel")
            #expect(await screen.becomes { !isPreviewing() && !screen.session.isFlipped && screen.find("Back to Style") != nil })

            try await screen.click("Claude · Answer")
            try await screen.press("\u{1B}", code: 53)
            #expect(await screen.becomes { !isPreviewing() && !screen.session.isFlipped && !screen.hasLeft })
            #expect(title == "Second")
        }

        @Test func whatIsBeingWrittenIsInTheListWhenItOpens() async throws {
            defer { screen.window.close() }
            try await screen.click("Show inspector")
            try await screen.press("e", code: 14, .command)
            #expect(await screen.becomes { store.cardBeingWritten == ids[0] })
            try await screen.settle(300)
            try await screen.press("!")
            try await screen.click("History")
            #expect(await screen.becomes { store.cardBeingWritten == nil && screen.find("Back to Style") != nil })
            #expect(title == "Second!" && store.versions(of: ids[0]).count == 4)
            #expect(await screen.becomes { screen.find("You · Question") != nil })
        }

        @Test func leavingEndsThePreview() async throws {
            defer { screen.window.close() }
            try await openHistory()
            // The back arrow.
            try await screen.click("Claude · Question")
            try await screen.click("Back to Style")
            #expect(await screen.becomes { !isPreviewing() && screen.find("Back to Style") == nil })
            // Another card.
            try await screen.click("History")
            try await screen.settle(400)
            try await screen.click("Claude · Question")
            screen.session.select(ids[1])
            try await screen.settle()
            #expect(await screen.becomes { !isPreviewing() })
            screen.session.select(ids[0])
            try await screen.settle(400)
            // Focus mode.
            try await screen.click("Claude · Question")
            #expect(await screen.becomes { isPreviewing() })
            try await screen.press(".", .command)
            try await screen.settle(500)
            #expect(await screen.becomes { !isPreviewing() && title == "Second" })
        }

        @Test func aClickOnTheCardKeepsThePreviewAndOneOutsideEndsIt() async throws {
            defer { screen.window.close() }
            try await openHistory()
            try await screen.click("Claude · Question")
            try await screen.click(at: CGPoint(x: 740, y: 450))
            #expect(await screen.becomes { isPreviewing() })
            try await screen.click(at: CGPoint(x: 330, y: 700))
            try await screen.settle(400)
            #expect(await screen.becomes { !isPreviewing() && screen.find("Back to Style") == nil && title == "Second" })
        }

        @Test func claudesEditIsSavedBehindThePreview() async throws {
            defer { screen.window.close() }
            try await openHistory()
            try await screen.click("Claude · Question")
            store.write(CardText(front: [Block(.title, "Third")], back: [Block(.title, "Both new")]), of: ids[0], by: .claude)
            try await screen.settle(400)
            #expect(await screen.becomes { isPreviewing() && title == "Third" })
            #expect(store.versions(of: ids[0]).count == 4)
            try await screen.click("Restore")
            #expect(title == "Second")
        }
    }
}

extension StudyScreenTests {
    /// Cards that have never been rated say so, in the queue and on the stage.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct Tag {
        private let store = LibraryStore(fileURL: nil)

        /// How many tags can be seen. The answer side has none.
        private func tags(_ screen: StudyScreen) -> Int { screen.count("New") }

        @Test func theTagGoesWithTheFirstRatingAndComesBackWithUndo() async throws {
            let deck = store.createDeck("Studied").id
            let ids = store.addCards(["First", "Second"].map { CardText(front: [Block(.title, $0)], back: [Block(.title, "Answer")]) }, toDeck: deck)
            let screen = try await StudyScreen(store: store, deck: deck)
            defer { screen.window.close() }
            // One for each row, and one on the card.
            #expect(await screen.becomes { tags(screen) == 3 })
            try await screen.press(" ")
            #expect(await screen.becomes { tags(screen) == 2 })

            // It comes back in the same session, without the tag.
            try await screen.press("j")
            #expect(store.card(ids[0])?.isNew == false && screen.session.queue == [ids[1], ids[0]])
            #expect(await screen.becomes { tags(screen) == 2 })
            screen.session.select(ids[0])
            #expect(await screen.becomes { tags(screen) == 1 })

            store.undoReview(of: ids[0])
            #expect(await screen.becomes { tags(screen) == 3 })
        }

        @Test func theTagHidesBehindAnOldVersionButNotWhileWriting() async throws {
            let deck = store.createDeck("Studied").id
            _ = store.addCards([CardText(front: [Block(.title, "Only")], back: [Block(.title, "Answer")])], toDeck: deck)
            let screen = try await StudyScreen(store: store, deck: deck)
            defer { screen.window.close() }
            #expect(await screen.becomes { tags(screen) == 2 })
            try await screen.press("e", code: 14, .command)
            #expect(await screen.becomes { store.cardBeingWritten != nil && tags(screen) == 2 })
            try await screen.press("e", code: 14, .command)

            try await screen.click("Show inspector")
            try await screen.click("History")
            try await screen.click("Claude · Both sides")
            #expect(await screen.becomes { tags(screen) == 1 })
            try await screen.press("\u{1B}", code: 53)
            #expect(await screen.becomes { tags(screen) == 2 })
        }
    }
}

/// The study screen in a window that takes keys and clicks without coming to the front.
@MainActor
final class StudyScreen {
    private final class KeyWindow: PointerWindow {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { false }
    }

    let store: LibraryStore
    let session: StudySession
    let window: NSWindow
    private(set) var hasLeft = false

    /// Studies one deck, or today's review if there's none.
    /// - Parameter hovers: For tests that use `hover(at:)`.
    init(store: LibraryStore? = nil, deck: Deck.ID? = nil, tutor: Tutor? = nil, hovers: Bool = false) async throws {
        FontLibrary.registerBundledFonts()
        let store = store ?? LibraryStore(fileURL: nil)
        self.store = store
        session = StudySession(cards: deck.flatMap { store.deck($0) }?.cards.map(\.id) ?? store.dueCards.map(\.id), deckID: deck)
        window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 1300, height: 900), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // As the view is put in, it notes whether the pointer is inside, and it ignores every move until it is.
        if hovers { (window as? KeyWindow)?.pointer = CGPoint(x: 1, y: 1) }
        (window as? KeyWindow)?.show(StudyView(session: session, exit: { [weak self] in self?.hasLeft = true }).environment(store).environment(\.tutor, tutor))
        window.orderBack(nil)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        try await settle()
    }

    /// Gives it a few seconds to come true, as other tests share the main thread.
    func becomes(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<60 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(80))
        }
        return condition()
    }

    func settle(_ milliseconds: Int = 150) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }

    func press(_ character: String, code: UInt16 = 0, _ modifiers: NSEvent.ModifierFlags = []) async throws {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code
        ))
        if !modifiers.contains(.command) || !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
        try await settle()
    }
}

/// What a control is called to VoiceOver is how the tests find it.
extension StudyScreen {
    /// How many controls or texts there are with exactly this label. A row's label has its other texts in it too.
    func count(_ label: String) -> Int {
        func count(_ element: Any) -> Int {
            guard let element = element as? NSObject else { return 0 }
            let names = ["accessibilityLabel", "accessibilityValue"].compactMap { key in
                element.responds(to: Selector(key)) ? element.value(forKey: key) as? String : nil
            }
            let isMatch = names.contains { $0.components(separatedBy: ", ").contains(label) }
            let children = element.responds(to: Selector(("accessibilityChildren"))) ? element.value(forKey: "accessibilityChildren") as? [Any] : nil
            return (isMatch ? 1 : 0) + (isMatch ? 0 : (children ?? []).map(count).reduce(0, +))
        }
        return window.contentView.map(count) ?? 0
    }

    func find(_ label: String) -> NSWindow.Control? { window.control(label) }

    /// The rows of the queue, on screen.
    var rows: [CGRect] {
        func search(_ element: Any) -> [CGRect] {
            guard let element = element as? NSObject else { return [] }
            let children = element.responds(to: Selector(("accessibilityChildren"))) ? element.value(forKey: "accessibilityChildren") as? [Any] : nil
            let frame = element.responds(to: Selector(("accessibilityFrame"))) ? (element.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue : nil
            let isRow = frame.map { $0.width > 200 && $0.width < 288 && $0.height > 60 && $0.height < 100 } ?? false
            return (isRow ? [frame!] : []) + (children ?? []).flatMap(search)
        }
        return window.contentView.map(search) ?? []
    }

    func click(_ label: String, _ location: SourceLocation = #_sourceLocation) async throws {
        #expect(await becomes { self.find(label) != nil }, "\(label) isn't there", sourceLocation: location)
        // It may still be sliding into place.
        try await settle(350)
        let frame = window.convertFromScreen(try #require(find(label), sourceLocation: location).frame)
        try await click(at: CGPoint(x: frame.midX, y: window.contentView!.frame.height - frame.midY))
    }

    /// From the window's top left.
    func click(at point: CGPoint) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { try await mouse(type, at: point) }
        try await settle(200)
    }

    /// Moves the pointer as far as the window knows, from its top left. The real one stays where it is.
    func hover(at point: CGPoint) async throws { try await (window as? KeyWindow)?.hover(at: point) }

    /// From the window's top left.
    func mouse(_ type: NSEvent.EventType, at point: CGPoint, _ flags: NSEvent.ModifierFlags = []) async throws {
        NSApp.postEvent(try #require(NSEvent.mouseEvent(
            with: type, location: CGPoint(x: point.x, y: window.contentView!.frame.height - point.y), modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
        )), atStart: false)
        try await Task.sleep(for: .milliseconds(40))
    }

    func press(_ character: String, _ modifiers: NSEvent.ModifierFlags) async throws { try await press(character, code: 0, modifiers) }
}

/// A window that can say the pointer is somewhere it isn't, which SwiftUI asks before it takes anything as a hover. From then
/// on, the real one does nothing in it, or a hover would end as soon as someone moves the mouse.
class PointerWindow: NSPanel {
    var pointer: CGPoint? { didSet { ignoreRealMouse() } }
    override var mouseLocationOutsideOfEventStream: NSPoint { pointer ?? super.mouseLocationOutsideOfEventStream }

    private static let moves: NSEvent.EventTypeMask = [.mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate]
    private var monitor: Any?

    private func ignoreRealMouse() {
        guard pointer != nil, monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: Self.moves) { [weak self] in $0.window === self ? nil : $0 }
    }

    /// macOS gives some of them straight to the window, where the monitor doesn't see them. The tests' own go to its content.
    override func sendEvent(_ event: NSEvent) {
        if pointer != nil, Self.moves.contains(NSEvent.EventTypeMask(rawValue: 1 << event.type.rawValue)) { return }
        super.sendEvent(event)
    }

    override func close() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        super.close()
    }

    /// Where SwiftUI has the pointer, from the top left. While it stays in the window, it only says so for the first move.
    private var seen: CGPoint?
    private var hasHovered = false

    func show(_ view: some View) {
        contentView = NSHostingView(rootView: view.onContinuousHover(coordinateSpace: .global) { [weak self] in
            if case .active(let place) = $0 { self?.seen = place } else { self?.seen = nil }
        })
    }

    /// Moves the pointer as far as the window knows, from its top left. The real one stays where it is.
    ///
    /// Now and then macOS has nothing hovered over, also when someone is using the mouse. That says nothing about the app, so
    /// the test is skipped then. If the window as a whole sees the pointer and a button doesn't, it still fails.
    func hover(at point: CGPoint) async throws {
        let place = CGPoint(x: point.x, y: frame.height - point.y)
        for _ in 0..<5 {
            // Nothing is hovered over in a window that's under another, and it takes a moment to come up.
            orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(100))
            pointer = place
            contentView?.mouseMoved(with: try #require(NSEvent.mouseEvent(
                with: .mouseMoved, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0
            )))
            try await Task.sleep(for: .milliseconds(500))
            if let seen, hasHovered || hypot(seen.x - point.x, seen.y - point.y) < 2 {
                hasHovered = true
                return
            }
        }
        try Test.cancel("macOS doesn't let anything be hovered over right now")
    }
}

extension NSWindow {
    /// A control as accessibility describes it.
    struct Control {
        /// On screen.
        let frame: CGRect
        let isEnabled: Bool
    }

    func control(_ label: String) -> Control? {
        // SwiftUI's elements have the usual methods, but don't say so to Swift.
        func value(_ key: String, _ element: NSObject) -> Any? {
            element.responds(to: Selector(key)) ? element.value(forKey: key) : nil
        }
        func search(_ element: Any) -> Control? {
            guard let element = element as? NSObject else { return nil }
            for child in value("accessibilityChildren", element) as? [Any] ?? [] {
                if let match = search(child) { return match }
            }
            // A menu's title has attributes.
            let names = ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"]
                .compactMap { value($0, element) }.compactMap { $0 as? String ?? ($0 as? NSAttributedString)?.string }
            guard names.contains(where: { $0 == label || (label.count > 12 && $0.contains(label)) }),
                  let frame = value("accessibilityFrame", element) as? CGRect, !frame.isEmpty else { return nil }
            return Control(frame: frame, isEnabled: element.value(forKey: "accessibilityEnabled") as? Bool ?? true)
        }
        return contentView.flatMap(search)
    }
}
