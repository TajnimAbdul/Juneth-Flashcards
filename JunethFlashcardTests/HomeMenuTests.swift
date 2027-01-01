import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

/// Clicks and types on the home screen, and asks it for the menu that a right-click would open.
///
/// Tests that type on it go here too, as windows open at the same time take the keyboard from each other.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeMenuTests {
    private let store = LibraryStore(fileURL: nil)
    private let opened = Opened()
    private let window = Panel(contentRect: CGRect(x: 0, y: 0, width: 1300, height: 1200), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)

    /// Can say that the pointer is somewhere it isn't, which SwiftUI asks before it takes anything as a hover.
    private final class Panel: NSPanel {
        var pointer: CGPoint?
        override var mouseLocationOutsideOfEventStream: NSPoint { pointer ?? super.mouseLocationOutsideOfEventStream }
        private var realMouse: Any?

        /// Or the real pointer could end a hover as it moves.
        func ignoreRealMouse() {
            realMouse = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .mouseEntered, .mouseExited]) { [weak self] in
                $0.window === self ? nil : $0
            }
        }

        override func close() {
            realMouse.map(NSEvent.removeMonitor)
            realMouse = nil
            super.close()
        }
    }

    /// What was opened to study.
    private final class Opened {
        var deck: Deck.ID?
        var card: Card.ID?
        /// How often the settings were asked for.
        var settings = 0
    }

    private static let create = ["New folder", "New deck"]

    init() async throws {
        FontLibrary.registerBundledFonts()
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        let opened = opened
        let home = HomeView(studyToday: { _ in }, study: { (opened.deck, opened.card) = ($0.id, $1) }, openSettings: { opened.settings += 1 })
        // As the view is put in, it notes whether the pointer is inside, and it ignores every move until it is.
        window.pointer = CGPoint(x: 1, y: 1)
        window.ignoreRealMouse()
        window.contentView = NSHostingView(rootView: home.standardTitleBar().environment(store))
        window.orderBack(nil)
        try await settle()
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(500)) }

    /// `y` is down from the top of the window.
    private func menu(_ x: CGFloat, _ y: CGFloat) throws -> NSMenu? {
        let frame = try #require(window.contentView?.superview)
        let point = CGPoint(x: x, y: frame.bounds.height - y)
        let event = try #require(NSEvent.mouseEvent(
            with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
        // A view without a menu passes the click on to the one it's in.
        var view = frame.hitTest(point)
        while let here = view {
            if let menu = here.menu(for: event) {
                menu.delegate?.menuNeedsUpdate?(menu)
                return menu
            }
            view = here.superview
        }
        return nil
    }

    private func choices(_ x: CGFloat, _ y: CGFloat) throws -> [String] {
        try menu(x, y)?.items.filter { !$0.isSeparatorItem }.map(\.title) ?? []
    }

    private func mouse(_ type: NSEvent.EventType, _ point: CGPoint) throws {
        window.sendEvent(try #require(NSEvent.mouseEvent(
            with: type, location: CGPoint(x: point.x, y: window.frame.height - point.y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1
        )))
    }

    private func click(_ point: CGPoint) async throws {
        try mouse(.leftMouseDown, point)
        try mouse(.leftMouseUp, point)
        try await settle()
    }

    private func choose(_ title: String, _ x: CGFloat, _ y: CGFloat) async throws {
        let menu = try #require(try menu(x, y))
        menu.performActionForItem(at: try #require(menu.items.firstIndex { $0.title == title }))
        try await settle()
    }

    private func tile(_ id: UUID) throws -> CGPoint {
        try tile(at: try #require(store.items(in: nil).firstIndex { $0.id == id }))
    }

    /// The settings and then the bin come after everything else.
    private var settingsDeck: CGPoint { get throws { try tile(at: store.items(in: nil).count) } }
    private var bin: CGPoint { get throws { try tile(at: store.items(in: nil).count + 1) } }

    /// The middle of a tile's upper half, which stays in view for the first row.
    private func tile(at index: Int) throws -> CGPoint {
        let grid = TileGrid(width: 1152)
        let left = (window.frame.width - grid.width) / 2
        let top = try #require(stride(from: 600.0, to: 1200, by: 2).first { try choices(left + grid.frame(at: 0).midX, $0).contains("Rename") })
        let frame = grid.frame(at: index)
        return CGPoint(x: left + frame.midX, y: top + frame.minY + frame.height / 4)
    }

    @Test func aRightClickAnywhereOffersADeckAndAFolder() async throws {
        defer { window.close() }
        for y in stride(from: 10.0, to: 1200, by: 35) {
            for x in stride(from: 15.0, to: 1300, by: 60) {
                let choices = try choices(x, y)
                let expected = [Self.create, ["Rename"] + Self.create + ["Delete"], ["Open"] + Self.create, ["Open"] + Self.create + ["Empty…"]]
                #expect(expected.contains(choices), "at \(x), \(y)")
            }
        }
    }

    // MARK: Settings

    @Test func theGearAsksForTheSettings() async throws {
        defer { window.close() }
        try await click(CGPoint(x: 44, y: window.frame.height - 44))
        #expect(opened.settings == 1)
    }

    /// They're a deck too, just before the bin, but it can't be renamed, moved or deleted.
    @Test func theSettingsAreADeckBesideTheBin() async throws {
        defer { window.close() }
        let place = try settingsDeck, order = store.items(in: nil).map(\.id)
        #expect(window.control("Settings, 4 cards, 0% revealed") != nil)
        #expect(try choices(place.x, place.y) == ["Open"] + Self.create)
        try mouse(.leftMouseDown, place)
        let start = try tile(at: 0)
        for step in 1...10 {
            let part = CGFloat(step) / 10
            try mouse(.leftMouseDragged, CGPoint(x: place.x + (start.x - place.x) * part, y: place.y + (start.y - place.y) * part))
            try await Task.sleep(for: .milliseconds(10))
        }
        try mouse(.leftMouseUp, start)
        try await settle()
        #expect(store.items(in: nil).map(\.id) == order && opened.deck == nil)
        opened.settings = 0
        try await click(place)
        #expect(opened.settings == 1)
    }

    /// Puts the settings in the window, in place of the home screen, with a key and saved settings of their own.
    private func showSettings(_ section: SettingsSection, _ key: TutorKey, isStudying: Bool = false, defaults: UserDefaults) async throws {
        let view = SettingsView(key: key, isStudying: isStudying, start: section).environment(store).defaultAppStorage(defaults)
        window.contentView = NSHostingView(rootView: view)
        try await settle()
    }

    /// The middle of what has this label, or a point near its top, as it may go on out of sight.
    private func place(_ label: String, below: CGFloat? = nil) throws -> CGPoint {
        let control = try #require(window.control(label), "There's no \(label)")
        let frame = window.convertFromScreen(control.frame)
        return CGPoint(x: frame.midX, y: window.frame.height - (below.map { frame.maxY - $0 } ?? frame.midY))
    }

    /// Brings what has this label up into view on the card.
    private func scroll(to label: String) async throws {
        // The card's, which is the largest: the list of cards beside it scrolls too.
        func all(_ view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(all) }
        let scroll = try #require(window.contentView.map(all)?.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }), top = try place(label, below: 0).y
        let origin = scroll.contentView.bounds.origin
        scroll.contentView.scroll(to: CGPoint(x: origin.x, y: origin.y + top - 4 * TitleBar.height))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await settle()
    }

    @Test func theLimitOnNewCardsIsInTheSettings() async throws {
        defer { window.close() }
        let suite = UUID().uuidString
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        try await showSettings(.study, TutorKey(service: suite), defaults: UserDefaults(suiteName: suite)!)
        // Opening a menu waits for it to close, so it's read as it opens, then closed.
        var choices: [String] = [], ticked: [String] = []
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            MainActor.assumeIsolated {
                guard let menu = note.object as? NSMenu else { return }
                menu.delegate?.menuNeedsUpdate?(menu)
                let items = menu.items.filter { !$0.isSeparatorItem }
                choices = items.map(\.title)
                ticked = items.filter { $0.state == .on }.map(\.title)
                if let index = menu.items.firstIndex(where: { $0.title == "5" }) { menu.performActionForItem(at: index) }
                // It isn't ready to be closed until it has started taking events.
                menu.perform(#selector(NSMenu.cancelTrackingWithoutAnimation), with: nil, afterDelay: 0.1, inModes: [.eventTracking])
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        try await click(place("20"))
        #expect(choices == ["None", "5", "10", "15", "20", "30", "40", "50", "No limit"])
        #expect(ticked == ["20"])
        #expect(store.newCardLimit == .cards(5))
    }

    /// Holds the Option key down, or lets go of it.
    private func holdOption(_ isHeld: Bool) async throws {
        NSApp.postEvent(try #require(NSEvent.keyEvent(
            with: .flagsChanged, location: .zero, modifierFlags: isHeld ? .option : [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 58
        )), atStart: false)
        try await settle()
    }

    /// It's only for trying things out.
    @Test func finishingTheReviewIsHiddenBehindTheOptionKey() async throws {
        defer { window.close() }
        let suite = UUID().uuidString
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        try await showSettings(.study, TutorKey(service: suite), defaults: UserDefaults(suiteName: suite)!)
        #expect(!store.isReviewFinished && window.control("Finish") == nil && window.control("New cards a day") != nil)
        try await holdOption(true)
        _ = try place("Finish")
        try await holdOption(false)
        #expect(window.control("Finish") == nil)

        try await holdOption(true)
        try await click(place("Finish"))
        #expect(store.isReviewFinished)
        // Once it's finished, it can be brought back without the key.
        try await holdOption(false)
        #expect(window.control("Finish") == nil)
        _ = try place("Restore")
    }

    @Test func aKeyIsPastedAndRemovedInTheSettings() async throws {
        defer { window.close() }
        let suite = UUID().uuidString, key = TutorKey(service: suite)
        defer {
            UserDefaults().removePersistentDomain(forName: suite)
            try? key.remove()
        }
        try await showSettings(.tutor, key, defaults: UserDefaults(suiteName: suite)!)
        // The first click only gives the window the keyboard, if it's on text.
        try await click(place("Gemini API key"))
        try await click(place("API key"))
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.insertText("made-up-key-1234", replacementRange: editor.selectedRange())
        try await settle()
        try await click(place("Save"))
        #expect(key.ending == "1234")
        #expect(try key.read() == "made-up-key-1234")
        // It's only in the Keychain.
        #expect(!"\(UserDefaults(suiteName: suite)!.persistentDomain(forName: suite) ?? [:])".contains("made-up"))
        _ = try place("Replace")
        try await click(place("Remove"))
        #expect(key.ending == nil)
        _ = try place("Get a key")
    }

    @Test func instructionsAreSavedAsTheyreTypedAndCanBeReset() async throws {
        defer { window.close() }
        let suite = UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        try await showSettings(.tutor, TutorKey(service: suite), defaults: defaults)
        try await scroll(to: "Instructions")
        try await click(place("Reset"))
        try await click(place("Instructions for the tutor", below: 20))
        let editor = try #require(window.firstResponder as? NSTextView)
        #expect(editor.string == TutorPrompt.standard)
        editor.insertText("Be brief.", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        try await settle()
        #expect(TutorPrompt.current(in: defaults) == "Be brief.")
        try await click(place("Reset"))
        #expect(defaults.string(forKey: TutorPrompt.storageKey) == nil)
        #expect(editor.string == TutorPrompt.standard)
    }

    @Test func theReviewCantBeFinishedWhileStudying() async throws {
        defer { window.close() }
        let suite = UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        try await showSettings(.study, TutorKey(service: suite), isStudying: true, defaults: defaults)
        try await holdOption(true)
        try await click(place("Finish"))
        try await holdOption(false)
        #expect(!store.isReviewFinished)
        try await showSettings(.study, TutorKey(service: suite), defaults: defaults)
        try await holdOption(true)
        try await click(place("Finish"))
        try await holdOption(false)
        #expect(store.isReviewFinished)
    }

    @Test func choosingMakesOneAndNamesIt() async throws {
        defer { window.close() }
        let (decks, folders) = (store.decks.count, store.folders.count)
        try await choose("New deck", 30, 300)
        #expect(store.decks.count == decks + 1 && store.folders.count == folders)
        // Its name is being typed on its tile.
        #expect(window.firstResponder is NSText)

        let first = try #require(store.items(in: nil).first)
        window.makeFirstResponder(nil)
        try await settle()
        try await choose("New folder", 30, 300)
        #expect(store.folders.count == folders + 1)
        #expect(store.items(in: nil).first?.id == first.id)
    }

    @Test func aTilesMenuMakesOneToo() async throws {
        defer { window.close() }
        let decks = store.decks.count
        let point = try tile(try #require(store.items(in: nil).first).id)
        try await choose("New deck", point.x, point.y)
        #expect(store.decks.count == decks + 1)
    }

    /// Folders don't go in one another.
    @Test func anOpenFolderOffersOnlyADeckWhichGoesInIt() async throws {
        defer { window.close() }
        let folder = try #require(store.folders.first)
        let point = try tile(folder.id)
        try await click(point)
        #expect(try choices(30, 1100) == ["New deck"])
        let decks = store.decks(in: folder).count
        try await choose("New deck", 30, 1100)
        #expect(store.decks(in: folder).count == decks + 1)
    }

    @Test func whatIsDeletedCanBeRestoredFromTheBin() async throws {
        defer { window.close() }
        let deck = try #require(store.decks.first), before = store.items(in: nil)
        let point = try tile(deck.id)
        try await choose("Delete", point.x, point.y)
        #expect(store.deck(deck.id) == nil && store.binnedItems.map(\.title) == [deck.title])

        try await click(try bin)
        // The first tile, just under the top bar. Nothing is made in the bin.
        #expect(try choices(200, 160) == ["Restore", "Delete for good…"])
        #expect(try choices(30, 1100).isEmpty)
        try await choose("Restore", 200, 160)
        #expect(store.items(in: nil) == before && store.binnedItems.isEmpty)
    }

    @Test func aDeckDroppedOnTheBinIsDeleted() async throws {
        defer { window.close() }
        let deck = try #require(store.decks.first), count = store.items(in: nil).count
        let start = try tile(deck.id), end = try bin
        try mouse(.leftMouseDown, start)
        for step in 1...10 {
            let part = CGFloat(step) / 10
            try mouse(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part))
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(store.deck(deck.id) != nil)
        try mouse(.leftMouseUp, end)
        try await settle()
        #expect(store.items(in: nil).count == count - 1 && store.binnedItems.map(\.title) == [deck.title])
    }

    // MARK: The buttons in the top bar

    /// Moves the pointer as far as the window knows. The real one stays where it is.
    private func hover(_ x: CGFloat, _ y: CGFloat) async throws {
        let event = try #require(NSEvent.mouseEvent(
            with: .mouseMoved, location: CGPoint(x: x, y: window.frame.height - y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 0, pressure: 0
        ))
        // Nothing is hovered over in a window that's under another, and it takes a moment to come up.
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(100))
        window.pointer = event.locationInWindow
        window.contentView?.mouseMoved(with: event)
        try await settle()
    }

    /// How wide a button in the top bar is.
    private func width(_ label: String) throws -> CGFloat { try #require(window.control(label)).frame.width.rounded() }

    /// The name makes room for its circles, which are no two the same size and go by the alphabet.
    @Test func theNameTurnsIntoCirclesUnderThePointer() async throws {
        defer { window.close() }
        let sizes = LetterCircles.diameters(of: "Juneth")
        #expect(zip("juneth", sizes).sorted { $0.1 < $1.1 }.map(\.0) == Array("ehjntu") && Set(sizes).count == 6)
        let title = try #require(window.control(AppInfo.shortName)).frame, closed = title.width
        try await hover(TitleBar.contentInset + 20, TitleBar.height / 2)
        try await settle()
        #expect(try width(AppInfo.shortName) > closed + 5)
        try await hover(600, 600)
        try await settle()
        #expect(try abs(width(AppInfo.shortName) - closed) <= 1)
    }

    @Test func onlyTheCircleUnderThePointerIsOpen() async throws {
        defer { window.close() }
        let circle = TitleBar.controlHeight, edge = window.frame.width - Spacing.md
        #expect(try width("Create") == circle && width("Resume study") == circle)

        try await hover(edge - circle / 2, 26)
        let open = try width("Resume study"), search = try #require(window.control("Search all decks")).frame
        #expect(try open > 100 && width("Create") == circle)

        // Over to the far side of the +, which would slide out from under the pointer if it opened any less.
        try await hover(edge - open - Spacing.sm - circle + 2, 26)
        #expect(try width("Create") == open && width("Resume study") == circle)
        #expect(window.control("Search all decks")?.frame == search)
        try await hover(edge - open - Spacing.sm - circle + 3, 26)
        #expect(try width("Create") == open && width("Resume study") == circle)

        try await hover(edge - circle / 2, 26)
        #expect(try width("Create") == circle && width("Resume study") == open)
        try await hover(edge - circle / 2, 300)
        #expect(try width("Create") == circle && width("Resume study") == circle)
    }

    // MARK: Search

    private var typed: String? { (window.firstResponder as? NSTextView)?.string }

    private func press(_ characters: String, code: UInt16, _ flags: NSEvent.ModifierFlags = []) async throws {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: code
        ))
        if flags.isEmpty || !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
        try await settle()
    }

    private func search(for text: String) async throws {
        try await press("f", code: 3, .command)
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.insertText(text, replacementRange: editor.selectedRange())
        try await settle()
    }

    @Test func aCardThatIsFoundOpensItsDeckThere() async throws {
        defer { window.close() }
        let deck = try #require(store.decks.last)
        let card = try #require(store.addBlankCard(toDeck: deck.id))
        store.write([Block(.title, "Quokka")], on: .front, of: card)
        try await search(for: "quokka")
        // The first tile, under the heading.
        try await click(CGPoint(x: 200, y: 230))
        #expect(opened.deck == deck.id && opened.card == card)
    }

    /// It would keep the arrow keys from the carousel.
    @Test func theSearchTakesTheKeyboardOnlyWhenAsked() async throws {
        defer { window.close() }
        #expect(typed == nil)
        try await search(for: "quokka")
        #expect(typed == "quokka")
        try await press("\u{1B}", code: 53)
        #expect(typed == nil)
        try await press("f", code: 3, .command)
        #expect(typed == "")
    }

    /// Wherever on it the click lands. It goes through the app, as a real one does, so everything that watches for clicks sees it.
    @Test(arguments: [16.0, 90, 200]) func oneClickIsEnoughToStartTyping(x: CGFloat) async throws {
        defer { window.close() }
        let frame = window.convertFromScreen(try #require(window.control("Search all decks")).frame)
        let point = CGPoint(x: frame.minX + x, y: frame.midY)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            NSApp.postEvent(try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )), atStart: false)
            try await Task.sleep(for: .milliseconds(80))
        }
        try await settle()
        #expect(typed == "")
    }

    @Test func aDeckMadeWhileSearchingIsNamed() async throws {
        defer { window.close() }
        try await search(for: "quokka")
        let decks = Set(store.decks.map(\.id))
        try await choose("New deck", 30, 300)
        let made = try #require(store.decks.first { !decks.contains($0.id) })
        #expect(typed == made.title)
    }
}
