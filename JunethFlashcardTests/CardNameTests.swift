import AppKit
import Testing
@testable import JunethFlashcard

/// The title of the card being studied, in the glass beside the way home. With the other tests that click for real.
extension TypingTests {
    private func titled(_ names: [String?], store: LibraryStore = LibraryStore(fileURL: nil), tutor: Tutor? = nil) async throws -> (StudyScreen, [Card.ID]) {
        let deck = store.createDeck("Indexes")
        let cards = store.addCards(names.indices.map { CardText(front: [Block(.title, "Question \($0)?")], back: [Block(.title, "A")]) }, names: names, toDeck: deck.id)
        return (try await StudyScreen(store: store, deck: deck.id, tutor: tutor), cards)
    }

    @Test func aClickChangesItAndItsLettersDontRateTheCard() async throws {
        defer { window.close() }
        let (screen, cards) = try await titled(["Old", nil])
        defer { screen.window.close() }
        // The screen takes a while to be ready for keys, with other tests running.
        #expect(await screen.becomes { screen.find("Title, Old") != nil })
        try await screen.settle(500)
        try await screen.press(" ", code: 49)
        #expect(await screen.becomes { screen.session.isFlipped })
        try await screen.click("Title, Old")
        // The old one is selected, so typing replaces it. These keys would rate the card or turn it over.
        for key in ["J", "k", " ", "l", ";"] { try await screen.press(key, code: key == " " ? 49 : 0) }
        #expect(screen.store.card(cards[0])?.name == "Old" && screen.session.activeID == cards[0] && screen.session.isFlipped)
        try await screen.press("\r", code: 36)
        #expect(await screen.becomes { screen.store.card(cards[0])?.name == "Jk l;" && screen.find("Title, Jk l;") != nil })
        // The keys are the card's again, once the screen has caught up.
        try await screen.settle(500)
        try await screen.press("l")
        #expect(await screen.becomes { screen.session.activeID == cards[1] && screen.find("Add a title") != nil })
    }

    @Test func escapeKeepsTheOldOneAndAClickElsewhereTheNew() async throws {
        defer { window.close() }
        let (screen, cards) = try await titled([nil])
        defer { screen.window.close() }
        try await screen.click("Add a title")
        try await screen.press("x")
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.find("Add a title") != nil } && screen.store.card(cards[0])?.name == nil && !screen.hasLeft)
        try await screen.click("Add a title")
        for key in ["B", "f", "s"] { try await screen.press(key) }
        try await screen.click(at: CGPoint(x: 1200, y: 860))
        #expect(await screen.becomes { screen.store.card(cards[0])?.name == "Bfs" })
        // Leaving keeps it too. Cleared, the card goes by its question again.
        try await screen.click("Title, Bfs")
        try await screen.press("\u{7F}", code: 51)
        try await screen.click("Back to all decks")
        #expect(await screen.becomes { screen.hasLeft } && screen.store.card(cards[0])?.name == nil && screen.store.card(cards[0])?.title == "Question 0?")
    }

    @Test func aLongOneLeavesRoomForTheButtons() async throws {
        defer { window.close() }
        let (screen, _) = try await titled([String(repeating: "B-tree vs hash index ", count: 12)])
        defer { screen.window.close() }
        let title = try #require(screen.find("Title, " + String(repeating: "B-tree vs hash index ", count: 12).trimmingCharacters(in: .whitespaces))).frame
        let home = try #require(screen.find("Back to all decks")).frame, focus = try #require(screen.find("Enter focus mode")).frame
        #expect(title.minX > home.maxX && title.maxX < focus.minX && focus.minX - title.maxX < 40)
        #expect(abs(title.midY - home.midY) < 1)
    }

    /// Once something has been said in it. It follows the title as that changes.
    @Test func theChatHasIt() async throws {
        defer { window.close() }
        let store = LibraryStore(fileURL: nil), kit = try TutorKit(FakeGemini(.says("Hi.")), store: store), (screen, cards) = try await titled(["B-tree vs hash index"], store: store, tutor: kit.tutor)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        #expect(await screen.becomes { screen.find("New chat") != nil && screen.find("Context: B-tree vs hash index") != nil && kit.tutor.conversation.chat.cardID == cards[0] })
        await kit.ask("Hi")
        #expect(await screen.becomes { screen.find("New chat") == nil })
        #expect(kit.tutor.title(of: kit.tutor.conversation.chat) == "B-tree vs hash index")
        store.setNames([cards[0]: "Which index to use"])
        #expect(kit.tutor.title(of: kit.tutor.conversation.chat) == "Which index to use")
        #expect(await screen.becomes { screen.find("Context: Which index to use") != nil })
    }
}
