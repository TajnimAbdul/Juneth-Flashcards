import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

/// Asks the home screen for the menu that a right-click would open.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeMenuTests {
    private let store = LibraryStore(fileURL: nil)
    private let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 1300, height: 1200), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)

    private static let create = ["Create new deck", "Add a folder"]

    init() async throws {
        FontLibrary.registerBundledFonts()
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = NSHostingView(rootView: HomeView(studyToday: { _ in }, study: { _ in }).standardTitleBar().environment(store))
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

    /// The bin comes after everything else.
    private var bin: CGPoint { get throws { try tile(at: store.items(in: nil).count) } }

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
                let expected = [Self.create, ["Rename"] + Self.create + ["Delete"], ["Open"] + Self.create + ["Empty…"]]
                #expect(expected.contains(choices), "at \(x), \(y)")
            }
        }
    }

    @Test func theSettingsMenuChangesTheLimitOnNewCards() async throws {
        defer { window.close() }
        // Opening a menu waits for it to close, so it's read as it opens, then closed.
        var choices: [String] = [], ticked: [String] = []
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            MainActor.assumeIsolated {
                guard let menu = note.object as? NSMenu else { return }
                menu.delegate?.menuNeedsUpdate?(menu)
                if let submenu = menu.items.first(where: { $0.title == "New cards a day" })?.submenu {
                    submenu.delegate?.menuNeedsUpdate?(submenu)
                    choices = submenu.items.map(\.title)
                    ticked = submenu.items.filter { $0.state == .on }.map(\.title)
                    if let index = choices.firstIndex(of: "5") { submenu.performActionForItem(at: index) }
                }
                // It isn't ready to be closed until it has started taking events.
                menu.perform(#selector(NSMenu.cancelTrackingWithoutAnimation), with: nil, afterDelay: 0.1, inModes: [.eventTracking])
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        try await click(CGPoint(x: 44, y: window.frame.height - 44))
        #expect(choices == ["None", "5", "10", "15", "20", "30", "40", "50", "No limit"])
        #expect(ticked == ["20"])
        #expect(store.newCardLimit == .cards(5))
    }

    @Test func choosingMakesOneAndNamesIt() async throws {
        defer { window.close() }
        let (decks, folders) = (store.decks.count, store.folders.count)
        try await choose("Create new deck", 30, 300)
        #expect(store.decks.count == decks + 1 && store.folders.count == folders)
        // Its name is being typed on its tile.
        #expect(window.firstResponder is NSText)

        let first = try #require(store.items(in: nil).first)
        window.makeFirstResponder(nil)
        try await settle()
        try await choose("Add a folder", 30, 300)
        #expect(store.folders.count == folders + 1)
        #expect(store.items(in: nil).first?.id == first.id)
    }

    @Test func aTilesMenuMakesOneToo() async throws {
        defer { window.close() }
        let decks = store.decks.count
        let point = try tile(try #require(store.items(in: nil).first).id)
        try await choose("Create new deck", point.x, point.y)
        #expect(store.decks.count == decks + 1)
    }

    /// Folders don't go in one another.
    @Test func anOpenFolderOffersOnlyADeckWhichGoesInIt() async throws {
        defer { window.close() }
        let folder = try #require(store.folders.first)
        let point = try tile(folder.id)
        try await click(point)
        #expect(try choices(30, 1100) == ["Create new deck"])
        let decks = store.decks(in: folder).count
        try await choose("Create new deck", 30, 1100)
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
}
