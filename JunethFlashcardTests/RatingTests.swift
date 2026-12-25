import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

/// Rates cards on the study screen with the same key events a keyboard sends.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct RatingTests {
    /// Takes keys without having to come to the front.
    private final class KeyWindow: NSPanel {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { false }
    }

    private let store = LibraryStore(fileURL: nil)
    private let session: StudySession
    private let window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 1300, height: 900), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)

    init() async throws {
        FontLibrary.registerBundledFonts()
        session = StudySession(cards: store.dueCards.map(\.id))
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: StudyView(session: session, exit: {}).environment(store))
        window.orderBack(nil)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        try await settle()
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(300)) }

    private func press(_ character: String, code: UInt16 = 0, _ modifiers: NSEvent.ModifierFlags = []) async throws {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code
        ))
        if !modifiers.contains(.command) || !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
        try await settle()
    }

    @Test func eachKeyGivesItsRating() async throws {
        defer { window.close() }
        let ids = session.queue
        for (id, (key, rating)) in zip(ids, [("j", .again), ("k", .hard), ("l", .good), (";", .easy)] as [(String, Rating)]) {
            // Nothing to rate until the answer shows.
            try await press(key)
            #expect(session.activeID == id)
            try await press(" ")
            #expect(session.isFlipped)
            try await press(key)
            #expect(store.card(id)?.reviews.map(\.rating) == [rating])
        }
        #expect(session.queue == [ids[0], ids[1]])
        #expect(session.reviewed == [ids[2], ids[3]])
    }

    @Test func theKeysAreLettersWhileEditing() async throws {
        defer { window.close() }
        let id = try #require(session.activeID)
        try await press(" ")
        try await press("e", code: 14, .command)
        for key in ["j", "k", "l", ";"] { try await press(key) }
        #expect(session.activeID == id)
        try await press("e", code: 14, .command)
        #expect(store.card(id)?.back.first?.text.string.contains("jkl;") == true)
        #expect(store.card(id)?.reviews.isEmpty == true)
        try await press("l")
        #expect(store.card(id)?.reviews.map(\.rating) == [.good])
    }
}
