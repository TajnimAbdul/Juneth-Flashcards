import Testing
@testable import JunethFlashcard

@MainActor
struct SearchTests {
    private let store = LibraryStore(fileURL: nil)

    @Test func findsDecksAndFoldersByName() {
        #expect(store.matches(for: "NETWORK").items.map(\.title) == ["Networking"])
        #expect(store.matches(for: "semester").items.map(\.title) == ["Computer Science 1st Semester"])
    }

    @Test func findsCardsByEitherSideInFoldersToo() throws {
        let deck = try #require(store.decks.first), folder = try #require(store.folders.first)
        store.moveDeck(deck.id, to: folder.id)
        let card = try #require(store.addBlankCard(toDeck: deck.id))
        // A blank card is called "New card", but doesn't say it.
        #expect(!store.matches(for: "new card").cards.contains { $0.id == card })

        store.write([Block(.title, "Zebra crossing"), Block(.body, "First line\nsecond xylophone line")], on: .front, of: card)
        store.write([Block(.title, "Quokka")], on: .back, of: card)
        #expect(store.matches(for: "zébra").cards.map(\.line) == [nil])
        #expect(store.matches(for: "xylophone").cards.map(\.line) == ["second xylophone line"])
        let match = try #require(store.matches(for: "quokka").cards.first)
        #expect(match.id == card && match.deck.id == deck.id && match.line == "Quokka")
        #expect(store.matches(for: "wombat").isEmpty)

        store.delete(deck.id)
        #expect(store.matches(for: "quokka").isEmpty)
    }

    @Test func findsEquationsByTheirLatexAndNamesCardsAfterThem() throws {
        let id = try #require(store.addBlankCard(toDeck: store.decks[0].id))
        store.write([Block(.title, RichText(runs: [.init(text: "Why "), .equation("e^{i\\pi} = -1"), .init(text: "?")]))], on: .front, of: id)
        store.write([Block(.title), Block(.equation, "\\cos\\pi")], on: .back, of: id)
        #expect(store.matches(for: "i\\pi").cards.map(\.id) == [id])
        #expect(store.matches(for: "cos").cards.map(\.line) == ["\\cos\\pi"])
        #expect(store.card(id)?.title == "Why e^{i\\pi} = -1?" && store.card(id)?.richTitle.hasEquation == true)
        store.write([Block(.title), Block(.equation, "a+b")], on: .front, of: id)
        #expect(store.card(id)?.title == "a+b" && store.card(id)?.richTitle.runs == [.equation("a+b")])
    }

    @Test func aLongLineIsCutDownToThePartWithTheText() {
        let line = String(repeating: "a", count: 100) + "needle" + String(repeating: "b", count: 100)
        #expect(line.excerpt(around: "Needle", longest: 80, before: 2, after: 3) == "…aaneedlebbb…")
        #expect(line.excerpt(around: "needle", longest: 300, before: 2, after: 3) == line)
    }
}
