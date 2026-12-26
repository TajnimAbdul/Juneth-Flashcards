import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

@MainActor
struct CardHistoryTests {
    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_790_000_000)
        func wait(minutes: Double) { now += minutes * 60 }
        func wait(days: Int) { now = Calendar.current.date(byAdding: .day, value: days, to: now)! }
    }

    private let clock = Clock()
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    private func makeStore(onDisk: Bool = false) -> LibraryStore {
        let clock = clock
        return LibraryStore(fileURL: onDisk ? folder.appending(path: "library.json") : nil, now: { clock.now })
    }

    private func newCard(in store: LibraryStore, _ title: String) throws -> Card.ID {
        let id = try #require(store.addBlankCard(toDeck: store.decks[0].id))
        rewrite(title, id, store)
        return id
    }

    /// Keeps the block, as typing does.
    private func rewrite(_ title: String, _ id: Card.ID, _ store: LibraryStore, on side: Card.Side = .front) {
        guard var blocks = store.card(id)?[side] else { return }
        blocks[0].text = RichText(title)
        store.write(blocks, on: side, of: id)
    }

    private func titles(_ id: Card.ID, _ store: LibraryStore) -> [String] { store.versions(of: id).map { $0.text.front[0].text.string } }

    private func file(_ id: Card.ID) -> URL { folder.appending(path: "history/\(id.uuidString).json") }

    // MARK: Replaying

    /// Any page can be turned into any other, and the log stays right through saving and loading.
    @Test(arguments: 1...12) func replayingTheLogGivesEveryVersion(seed: UInt64) throws {
        var random = Numbers(state: seed)
        var text = CardText(front: [Block(.title, "Start")], back: [Block(.title)])
        var history = CardHistory(), versions = [text], now = clock.now
        for _ in 0..<45 {
            let old = text
            let side = Card.Side.allCases.randomElement(using: &random)!
            for _ in 0..<Int.random(in: 1...4, using: &random) { change(&text[side], &random) }
            guard text != old else { continue }
            now += 3600
            history.record(from: old, to: text, by: Bool.random(using: &random) ? .you : .claude, at: now, earliest: now)
            versions.append(text)
        }
        history = try JSONDecoder().decode(CardHistory.self, from: JSONEncoder().encode(history))
        #expect(history.isIntact)
        #expect(history.current == text)
        #expect(history.entries.map(\.text) == versions.reversed())
        for (entry, older) in zip(history.entries, history.entries.dropFirst()) { #expect(entry.previous == older.text) }
    }

    private struct Numbers: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (state ^ (state >> 29)) &* 0xBF58_476D_1CE4_E5B9
        }
    }

    private func change(_ blocks: inout [Block], _ random: inout Numbers) {
        let index = blocks.indices.randomElement(using: &random)!
        let words = ["heap", " ", "é", "e\u{301}", "👩‍👩‍👧", "🇬🇧", "\n", "x = 1"]
        switch Int.random(in: 0..<6, using: &random) {
        case 0:
            blocks.insert(Block([.body, .bullet, .code].randomElement(using: &random)!, words.randomElement(using: &random)!), at: index + 1)
        case 1 where blocks.count > 1: blocks.remove(at: index)
        case 2: blocks.shuffle(using: &random)
        case 3:
            blocks[index].decoration = [nil, .focus, .block].randomElement(using: &random)!
            blocks[index].level = Int.random(in: 0...2, using: &random)
        case 4:
            let styles: InlineStyles = [[], .bold, .code, [.bold, .italic]].randomElement(using: &random)!
            blocks[index].text = blocks[index].text + RichText(words.randomElement(using: &random)!, styles)
        default:
            blocks[index].text = RichText(String(blocks[index].text.string.dropFirst())) + RichText(words.randomElement(using: &random)!)
        }
    }

    @Test func aSmallEditIsASmallChange() {
        let blocks = [Block(.title, "Heap"), Block(.body, "A tree"), Block(.bullet, "Fast"), .separator(.light)]
        var edited = blocks
        edited[1].text = RichText("A binary tree")
        #expect(BlockChange.between(blocks, edited) == [.retype(blocks[1].id, at: 2, removing: 0, inserting: RichText("binary "))])
        #expect(BlockChange.between(blocks, [blocks[0], blocks[3], blocks[1], blocks[2]]) == [.move(blocks[3].id, to: 1)])
        edited = blocks
        edited[2].decoration = .focus
        #expect(BlockChange.between(blocks, edited) == [.restyle(blocks[2].id, .init(edited[2]))])
        #expect(BlockChange.between(blocks, Array(blocks.dropFirst())) == [.remove(blocks[0].id)])
        #expect(BlockChange.between(blocks, blocks).isEmpty)
    }

    // MARK: What makes a version

    @Test func editsLessThanTenMinutesApartAreOneVersion() throws {
        let store = makeStore()
        let id = try newCard(in: store, "One")
        for title in ["Two", "Three", "Four"] {
            clock.wait(minutes: 9.9)
            rewrite(title, id, store)
        }
        #expect(titles(id, store) == ["Four"])
        #expect(store.versions(of: id)[0].date == clock.now)
        clock.wait(minutes: 10)
        rewrite("Five", id, store)
        #expect(titles(id, store) == ["Five", "Four"])
        #expect(store.versions(of: id).map(\.isCurrent) == [true, false])
        #expect(store.card(id)?.revision == 5)
    }

    @Test func claudesEditsAndRestoresAreAlwaysVersionsOfTheirOwn() throws {
        let store = makeStore()
        let id = try newCard(in: store, "Mine")
        for title in ["Claude's", "Claude's again"] {
            store.write(CardText(front: [Block(.title, title)], back: [Block(.title, "Both")]), of: id, by: .claude)
        }
        rewrite("Mine again", id, store)
        #expect(titles(id, store) == ["Mine again", "Claude's again", "Claude's", "Mine"])
        #expect(store.versions(of: id).map(\.author) == [.you, .claude, .claude, .you])
        #expect(store.versions(of: id).map(\.sides) == [[.front], [.front], [.front, .back], [.front]])

        let oldest = try #require(store.versions(of: id).last)
        store.restore(oldest, on: id)
        rewrite("After", id, store)
        #expect(titles(id, store) == ["After", "Mine", "Mine again", "Claude's again", "Claude's", "Mine"])
        #expect(store.versions(of: id)[1].restoredFrom == .init(id: oldest.id, date: oldest.date))
    }

    @Test func nothingIsRecordedWhenNothingIsWritten() throws {
        let store = makeStore()
        let id = try newCard(in: store, "Same")
        let deck = store.decks[0].id
        clock.wait(minutes: 60)
        rewrite("Same", id, store)
        store.write([Block(.body)], on: .back, of: id)
        store.recordReview(of: id, rating: .good, comesBack: false)
        store.setStyle(CardStyle(typeface: .mono), forDeck: deck)
        store.moveCard(id, asIn: [id] + store.decks[0].cards.map(\.id).filter { $0 != id })
        #expect(titles(id, store) == ["Same"])
        #expect(store.card(id)?.revision == 1)

        // Typed, saved in the middle, and taken out again.
        rewrite("Same!", id, store)
        rewrite("Same", id, store)
        #expect(titles(id, store) == ["Same"])
    }

    @Test func restoringChangesOnlyTheTextAndCanBeUndone() throws {
        let store = makeStore()
        let id = try newCard(in: store, "First")
        clock.wait(minutes: 20)
        store.recordReview(of: id, rating: .good, comesBack: false)
        store.write(CardText(front: [Block(.title, "Second"), Block(.code, "x")], back: [Block(.title, "Answer")]), of: id, by: .claude)
        let edited = try #require(store.card(id))

        store.restore(try #require(store.versions(of: id).last), on: id)
        let restored = try #require(store.card(id))
        #expect(restored.front.map(\.text.string) == ["First"] && restored.back.isBlank)
        #expect(restored.schedule == edited.schedule && restored.createdOn == edited.createdOn)
        #expect(restored.revision == edited.revision + 1)

        store.restore(store.versions(of: id)[1], on: id)
        #expect(store.card(id)?.text == edited.text)
        #expect(titles(id, store) == ["Second", "First", "Second", "First"])
        // The one that's showing already.
        store.restore(store.versions(of: id)[0], on: id)
        #expect(store.versions(of: id).count == 4)
    }

    @Test func onlyTheLast50VersionsAreKept() throws {
        let store = makeStore(onDisk: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try newCard(in: store, "Version 1")
        for number in 2...73 {
            clock.wait(minutes: 11)
            rewrite("Version \(number)", id, store)
        }
        let expected = (24...73).reversed().map { "Version \($0)" }
        #expect(titles(id, store) == expected)
        #expect(store.versions(of: id).last?.previous == nil)

        let saved = try JSONDecoder().decode(CardHistory.self, from: Data(contentsOf: file(id)))
        #expect(saved.versions.count == 50 && saved.isIntact)
        let checkpoints = saved.versions.indices.filter { saved.versions[$0].checkpoint != nil }
        #expect(checkpoints.first == 0)
        for (one, next) in zip(checkpoints, checkpoints.dropFirst()) { #expect(next - one <= 10) }
        #expect(titles(id, makeStore(onDisk: true)) == expected)
    }

    // MARK: Cards from before, and histories that went wrong

    @Test func aCardFromBeforeStartsWithWhatItSaid() throws {
        let store = makeStore()
        let card = store.decks[0].cards[0]
        #expect(store.versions(of: card.id).map(\.text) == [card.text])
        #expect(store.versions(of: card.id)[0].isCurrent && store.versions(of: card.id)[0].previous == nil)
        rewrite("Changed", card.id, store)
        let versions = store.versions(of: card.id)
        #expect(versions.count == 2)
        #expect(versions[1].text == card.text && versions[1].previous == nil && versions[1].date <= clock.now)
        #expect(versions[0].previous == card.text)
    }

    @Test func blankVersionsAreNotListed() throws {
        let store = makeStore()
        let id = try #require(store.addBlankCard(toDeck: store.decks[0].id))
        #expect(store.versions(of: id).isEmpty)
        rewrite("Written", id, store)
        clock.wait(minutes: 20)
        rewrite("", id, store)
        #expect(titles(id, store) == ["Written"])
        #expect(store.versions(of: id).map(\.isCurrent) == [false])
        clock.wait(minutes: 20)
        rewrite("Again", id, store)
        #expect(titles(id, store) == ["Again", "Written"])
    }

    /// As after a crash between saving the card and its history.
    @Test func theCardWinsWhenItsHistoryIsOutOfStep() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(onDisk: true)
        let id = try newCard(in: store, "One")
        let behind = try Data(contentsOf: file(id))
        clock.wait(minutes: 20)
        rewrite("Two", id, store)
        try behind.write(to: file(id))

        let relaunched = makeStore(onDisk: true)
        #expect(relaunched.card(id)?.title == "Two")
        #expect(titles(id, relaunched) == ["Two", "One"])
        clock.wait(minutes: 20)
        rewrite("Three", id, relaunched)
        #expect(titles(id, relaunched) == ["Three", "Two", "One"])
        #expect(titles(id, makeStore(onDisk: true)) == ["Three", "Two", "One"])
    }

    @Test(arguments: ["not json", "swapped", "missing"]) func damagedHistoryIsPutAsideAndStartsOver(damage: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(onDisk: true)
        let id = try newCard(in: store, "One")
        clock.wait(minutes: 20)
        rewrite("Two", id, store)
        switch damage {
        case "not json": try Data(damage.utf8).write(to: file(id))
        case "swapped":
            // Every change is there, but they don't fit.
            var saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file(id))) as? [String: Any])
            var versions = try #require(saved["versions"] as? [[String: Any]])
            versions[0]["edits"] = versions[1]["edits"]
            saved["versions"] = versions
            try JSONSerialization.data(withJSONObject: saved).write(to: file(id))
        default: try FileManager.default.removeItem(at: file(id))
        }

        let relaunched = makeStore(onDisk: true)
        #expect(relaunched.card(id)?.title == "Two")
        #expect(titles(id, relaunched) == ["Two"])
        rewrite("Three", id, relaunched)
        #expect(titles(id, relaunched) == ["Three", "Two"])
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "history").path)
        #expect(files.contains { $0.contains("unreadable") } == (damage != "missing"))
    }

    // MARK: Recently deleted

    @Test func historyGoesToTheBinAndBackWithItsCard() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(onDisk: true)
        let id = try newCard(in: store, "One")
        let deck = store.decks[0].id
        clock.wait(minutes: 20)
        rewrite("Two", id, store)
        func path() -> Bool { FileManager.default.fileExists(atPath: file(id).path) }

        store.deleteCard(id)
        #expect(path())
        store.restore(store.binnedItems[0].id)
        #expect(titles(id, store) == ["Two", "One"])

        store.delete(deck)
        #expect(path())
        store.restore(store.binnedItems[0].id)
        #expect(titles(id, makeStore(onDisk: true)) == ["Two", "One"])

        // For good.
        store.deleteCard(id)
        store.discard(store.binnedItems[0].id)
        #expect(!path())
    }

    @Test func historyIsGoneOnceTheBinIsEmptiedOrItsTimeIsUp() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(onDisk: true)
        let ids = try ["A", "B"].map { try newCard(in: store, $0) }
        func paths() -> [Bool] { ids.map { FileManager.default.fileExists(atPath: file($0).path) } }
        store.deleteCard(ids[0])
        store.emptyBin()
        #expect(paths() == [false, true])
        store.deleteCard(ids[1])
        clock.wait(days: 29)
        _ = makeStore(onDisk: true)
        #expect(paths() == [false, true])
        clock.wait(days: 1)
        _ = makeStore(onDisk: true)
        #expect(paths() == [false, false])
    }

    @Test func aClearedCardGoesToTheBinWithItsWriting() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(onDisk: true)
        let id = try newCard(in: store, "What is a heap?")
        // A few saves while it's being deleted.
        for title in ["What is", "W", ""] { rewrite(title, id, store) }
        #expect(store.card(id)?.isBlank == true)
        store.deleteCard(id)
        #expect(store.binnedItems.first?.title == "What is a heap?")
        store.restore(store.binnedItems[0].id)
        #expect(titles(id, store).first == "What is a heap?")

        // The same after a crash. One that was never written on is just gone.
        rewrite("", id, store)
        let blank = try #require(store.addBlankCard(toDeck: store.decks[0].id))
        let relaunched = makeStore(onDisk: true)
        #expect(relaunched.card(id) == nil && relaunched.card(blank) == nil)
        #expect(relaunched.binnedItems.map(\.title) == ["What is a heap?"])
        #expect(makeStore(onDisk: true).binnedItems.map(\.title) == ["What is a heap?"])
    }
}

/// Writes on the study screen, where the page is saved while it's being written.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct AutosaveTests {
    @Test func writingIsSavedAfterAPauseWithoutBeingDisturbed() async throws {
        let screen = try await StudyScreen()
        defer { screen.window.close() }
        let id = try #require(screen.session.activeID)
        try await screen.press("e", code: 14, .command)
        #expect(screen.store.cardBeingWritten == id)
        for key in ["\r", "h", "i", "\r"] { try await screen.press(key, code: key == "\r" ? 36 : 0) }
        #expect(screen.store.versions(of: id).count == 1)
        try await Task.sleep(for: .seconds(2.2))
        #expect(screen.store.versions(of: id).count == 2)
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

/// The study screen in a window that takes keys and clicks without coming to the front.
@MainActor
final class StudyScreen {
    private final class KeyWindow: NSPanel {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { false }
    }

    let store: LibraryStore
    let session: StudySession
    let window: NSWindow
    private(set) var hasLeft = false

    /// Studies one deck, or today's review if there's none.
    init(store: LibraryStore? = nil, deck: Deck.ID? = nil) async throws {
        FontLibrary.registerBundledFonts()
        let store = store ?? LibraryStore(fileURL: nil)
        self.store = store
        session = StudySession(cards: deck.flatMap { store.deck($0) }?.cards.map(\.id) ?? store.dueCards.map(\.id), deckID: deck)
        window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 1300, height: 900), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: StudyView(session: session, exit: { [weak self] in self?.hasLeft = true }).environment(store))
        window.orderBack(nil)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        try await settle()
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
