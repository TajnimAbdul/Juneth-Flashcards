import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

/// Goes through the settings' deck with real clicks and keys. With the typing tests, which run one at a time.
extension TypingTests {
    /// The settings in a window, as `StudyScreen` has the study screen.
    @MainActor
    final class SettingsScreen {
        private final class KeyWindow: PointerWindow {
            override var isKeyWindow: Bool { true }
            override var canBecomeKey: Bool { false }
        }

        /// The app's own screen, with the settings open.
        private struct Opened: View {
            let closed: () -> Void
            @State private var isShowingSettings = true
            var body: some View { RootView(isShowingSettings: $isShowingSettings).onChange(of: isShowingSettings) { closed() } }
        }

        let kit: TutorKit
        var window: NSWindow { panel }
        private let panel: KeyWindow
        private(set) var hasClosed = false

        /// - Parameter inApp: Over the home screen, with the app's title bar.
        init(_ start: SettingsSection = .general, scheme: ColorScheme = .light, inApp: Bool = false, set: (LibraryStore) -> Void = { _ in }) async throws {
            FontLibrary.registerBundledFonts()
            kit = try TutorKit(FakeGemini())
            set(kit.store)
            panel = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 1300, height: 900), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            if inApp {
                // It notes whether the pointer is inside as the view is put in, and ignores every move until it is.
                panel.pointer = CGPoint(x: 1, y: 1)
                (window.titlebarAppearsTransparent, window.titleVisibility) = (true, .hidden)
                panel.show(Opened { [weak self] in self?.hasClosed = true }.standardTitleBar()
                    .environment(kit.store).environment(\.tutor, kit.tutor).defaultAppStorage(kit.settings))
            } else {
                window.contentView = NSHostingView(rootView: SettingsView(key: kit.key, isStudying: false, start: start) { [weak self] in self?.hasClosed = true }
                    .environment(kit.store).environment(\.tutor, kit.tutor).defaultAppStorage(kit.settings))
            }
            window.orderBack(nil)
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            try await settle(300)
        }

        func settle(_ milliseconds: Int = 150) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }
        func find(_ label: String) -> NSWindow.Control? { window.control(label) }

        func becomes(_ condition: () -> Bool) async -> Bool {
            for _ in 0..<60 where !condition() { try? await Task.sleep(for: .milliseconds(80)) }
            return condition()
        }

        func press(_ character: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) async throws {
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code
            ))
            if !modifiers.contains(.command) || !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
            try await settle()
        }

        /// In the window's own coordinates.
        var slider: CGRect? {
            func find(_ element: Any) -> CGRect? {
                guard let element = element as? NSObject else { return nil }
                func value(_ key: String) -> Any? { element.responds(to: Selector((key))) ? element.value(forKey: key) : nil }
                if value("accessibilityRole") as? String == NSAccessibility.Role.slider.rawValue { return (value("accessibilityFrame") as? NSValue)?.rectValue }
                return (value("accessibilityChildren") as? [Any])?.lazy.compactMap(find).first
            }
            return window.contentView.flatMap(find).map(window.convertFromScreen)
        }

        func mouse(_ type: NSEvent.EventType, at point: CGPoint) throws {
            NSApp.postEvent(try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
            )), atStart: false)
        }

        /// From the window's bottom left, as the clicks here.
        func hover(_ point: CGPoint) async throws { try await panel.hover(at: CGPoint(x: point.x, y: panel.frame.height - point.y)) }

        /// What a right-click there would open.
        func menu(at point: CGPoint) throws -> NSMenu? {
            let event = try #require(NSEvent.mouseEvent(
                with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
            var view = window.contentView?.superview?.hitTest(point)
            while let here = view {
                if let menu = here.menu(for: event) { return menu }
                view = here.superview
            }
            return nil
        }

        func click(_ label: String, _ location: SourceLocation = #_sourceLocation) async throws {
            #expect(await becomes { self.find(label) != nil }, "\(label) isn't there", sourceLocation: location)
            try await settle(350)
            let frame = window.convertFromScreen(try #require(find(label), sourceLocation: location).frame)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                try mouse(type, at: CGPoint(x: frame.midX, y: frame.midY))
                try await settle(40)
            }
            try await settle(200)
        }
    }

    @Test func nextGoesThroughTheSettingsAndRoundAgain() async throws {
        defer { window.close() }
        let screen = try await SettingsScreen()
        defer { screen.window.close() }
        #expect(screen.find("Appearance") != nil && screen.find("System") != nil && screen.find("Show answer") == nil)
        for shown in ["New cards a day", "Restore from backup", "Default model", "System prompt text", "Appearance"] {
            try await screen.click("Next")
            #expect(await screen.becomes { screen.find(shown) != nil }, "\(shown)")
            // The one before has left.
            try await screen.settle(900)
        }
        #expect(screen.find("New cards a day") == nil)
        // Space does it too, and a row goes straight to its card.
        try await screen.press(" ", code: 49)
        #expect(await screen.becomes { screen.find("New cards a day") != nil })
        try await screen.settle(900)
        try await screen.click("Backups")
        #expect(await screen.becomes { screen.find("Restore from backup") != nil && screen.find("New cards a day") == nil })
        #expect(!screen.hasClosed)
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.hasClosed })
    }

    /// Where something is typed, Space is a letter.
    @Test func spaceIsALetterInAField() async throws {
        defer { window.close() }
        let screen = try await SettingsScreen(.tutor)
        defer { screen.window.close() }
        try await screen.click("Craft MCP link")
        #expect(await screen.becomes { screen.window.firstResponder is NSTextView })
        try await screen.settle(300)
        try await screen.press(" ", code: 49)
        try await screen.settle(300)
        #expect(screen.find("Default model") != nil && screen.find("Appearance") == nil)
    }

    /// It's on a card of its own, and ⌘E shows the Markdown that it's drawn from.
    @Test func theSystemPromptIsWrittenInMarkdown() async throws {
        defer { window.close() }
        let screen = try await SettingsScreen(.prompt)
        defer { screen.window.close() }
        func saved() -> String? { screen.kit.settings.string(forKey: TutorPrompt.storageKey) }
        #expect(screen.find("System prompt text") != nil && screen.find("Edit card") != nil && !(screen.window.firstResponder is NSTextView))
        try await screen.press("e", code: 14, .command)
        #expect(await screen.becomes { screen.window.firstResponder is NSTextView })
        let field = try #require(screen.window.firstResponder as? NSTextView)
        #expect(field.string == TutorPrompt.standard && screen.find("System prompt text") == nil && screen.find("Finish editing") != nil)

        field.insertText("", replacementRange: NSRange(location: 0, length: field.string.utf16.count))
        // A heading's marks, a style's shortcut, Space and the menu's key are all only what they are.
        for (character, code) in [("#", 20), ("#", 20), (" ", 49), ("/", 44), ("h", 4)] as [(String, UInt16)] { try await screen.press(character, code: code) }
        try await screen.press("b", code: 11, .command)
        field.insertText("\n- **Be** brief", replacementRange: field.selectedRange())
        try await screen.settle()
        let written = "## /h\n- **Be** brief"
        #expect(field.string == written && saved() == written)
        #expect(screen.find("Heading") == nil && screen.find("Heading 1") == nil)
        var looks: Set<NSFont> = []
        field.textStorage?.enumerateAttribute(.font, in: NSRange(location: 0, length: written.utf16.count)) { font, _, _ in if let font = font as? NSFont { looks.insert(font) } }
        #expect(looks == [PageStyle.style(.body, .cardDefault).nsFont])

        // Escape only finishes writing.
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.find("System prompt text") != nil } && !screen.hasClosed)
        #expect(!(screen.window.firstResponder is NSTextView) && saved() == written)
        try await screen.click("Reset")
        #expect(saved() == nil)
    }

    @Test func writingTheSystemPromptCanBeUndoneAndEndsWithAClickElsewhere() async throws {
        defer { window.close() }
        let screen = try await SettingsScreen(.prompt)
        defer { screen.window.close() }
        func saved() -> String? { screen.kit.settings.string(forKey: TutorPrompt.storageKey) }
        try await screen.click("Edit card")
        let field = try #require(screen.window.firstResponder as? NSTextView)
        field.insertText("Be funny. ", replacementRange: NSRange(location: 0, length: 0))
        try await screen.settle()
        #expect(saved()?.hasPrefix("Be funny. You are") == true)
        #expect(field.undoManager?.canUndo == true)
        field.undoManager?.undo()
        try await screen.settle()
        #expect(field.string == TutorPrompt.standard && saved() == nil)

        // At the end of a long one, the card scrolls along.
        field.setSelectedRange(NSRange(location: field.string.utf16.count, length: 0))
        field.insertText("\n\nLast", replacementRange: field.selectedRange())
        try await screen.settle(300)
        #expect(field.visibleRect.maxY > field.bounds.maxY - 30, "\(field.visibleRect) of \(field.bounds)")

        // Further up, the line stays clear of where the card fades out.
        let middle = (field.string as NSString).range(of: "## Explaining")
        field.setSelectedRange(NSRange(location: middle.location, length: 0))
        field.insertText("New ", replacementRange: field.selectedRange())
        try await screen.settle(300)
        let layout = try #require(field.layoutManager), container = try #require(field.textContainer)
        let line = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: middle, actualCharacterRange: nil), in: container)
        #expect(line.minY >= field.visibleRect.minY + CardFade.height - 1 && line.maxY <= field.visibleRect.maxY - CardFade.height + 1, "\(line) in \(field.visibleRect)")

        // Cleared, it's the standard one again.
        field.insertText("", replacementRange: NSRange(location: 0, length: field.string.utf16.count))
        try await screen.settle()
        try await screen.click("Next")
        #expect(await screen.becomes { screen.find("Appearance") != nil && screen.find("Edit card") == nil && screen.find("Finish editing") == nil })
        #expect(saved() == nil)
        // There's nothing to write on the other cards.
        try await screen.press("e", code: 14, .command)
        #expect(!(screen.window.firstResponder is NSTextView))
    }

    @Test func theInspectorHasASliderInPlaceOfDeleteAndHistory() async throws {
        defer { window.close() }
        let screen = try await SettingsScreen { $0.settingsReveal = 0.32 }
        defer { screen.window.close() }
        try await screen.click("Show inspector")
        #expect(await screen.becomes { screen.find("Mastery") != nil && screen.find("Choose backdrop") != nil })
        #expect(screen.find("Delete card") == nil && screen.find("History") == nil)
        #expect(screen.find("Card preview, 32% revealed") != nil || screen.find("32% revealed") != nil)
        // The deck's font, as for any other deck.
        try await screen.click("Mono")
        #expect(screen.kit.store.settingsDeck.style.typeface == .mono)
        try await screen.press(".", code: 47, .command)
        #expect(await screen.becomes { screen.find("Hide inspector") == nil && screen.find("Show inspector") == nil && screen.find("Next") != nil })
        // Escape leaves focus mode first.
        try await screen.settle(400)
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.find("Show inspector") != nil } && !screen.hasClosed)
    }

    @Test func theSliderIsDraggedWithTheInspectorOpen() async throws {
        defer { window.close() }
        let screen = try await SettingsScreen()
        defer { screen.window.close() }
        try await screen.click("Show inspector")
        #expect(await screen.becomes { screen.slider != nil })
        try await screen.settle(300)
        let slider = try #require(screen.slider), y = slider.midY
        let points = [0.02, 0.2, 0.4, 0.6].map { CGPoint(x: slider.minX + slider.width * $0, y: y) }
        for (index, point) in points.enumerated() {
            try screen.mouse(index == 0 ? .leftMouseDown : .leftMouseDragged, at: point)
            try await screen.settle(60)
        }
        try screen.mouse(.leftMouseUp, at: points[3])
        try await screen.settle(600)
        #expect(screen.find("Hide inspector") != nil)
        #expect(abs(screen.kit.store.settingsReveal - 0.6) < 0.06, "\(screen.kit.store.settingsReveal)")
    }

    /// As in the app, over the home screen and in a window with its title bar, which keeps clicks on anything but a control.
    @Test(arguments: ["Close settings", AppInfo.shortName]) func theButtonsInTheTitleBarWorkOverTheHomeScreen(closing button: String) async throws {
        defer { window.close() }
        let screen = try await SettingsScreen(inApp: true)
        defer { screen.window.close() }
        try await screen.settle(600)
        try await screen.click("Show inspector")
        #expect(await screen.becomes { screen.find("Hide inspector") != nil })
        try await screen.click("Enter focus mode")
        #expect(await screen.becomes { screen.find("Show inspector") == nil })
        // It's only there while the pointer is near the top.
        try await screen.hover(CGPoint(x: 1200, y: 860))
        try await screen.click("Exit focus")
        #expect(await screen.becomes { screen.find("Show inspector") != nil })
        try await screen.settle(500)
        try await screen.click(button)
        #expect(await screen.becomes { screen.hasClosed })
    }

    @Test func theHomeScreensMenuStaysAwayUntilTheSettingsClose() async throws {
        defer { window.close() }
        let screen = try await SettingsScreen(inApp: true)
        defer { screen.window.close() }
        try await screen.settle(600)
        // Below the rows, on the stage beside the card, and in the gap around the stage.
        let points = [CGPoint(x: 144, y: 150), CGPoint(x: 310, y: 450), CGPoint(x: 1294, y: 450)]
        for point in points { #expect(try screen.menu(at: point) == nil, "\(point)") }
        try await screen.press("\u{1B}", code: 53)
        #expect(await screen.becomes { screen.hasClosed })
        try await screen.settle(600)
        for point in points { #expect(try screen.menu(at: point) != nil, "\(point)") }
    }

    /// Only the cards, as pictures have no glass in them.
    @Test(arguments: [ColorScheme.light, .dark]) func howTheSettingsLook(scheme: ColorScheme) async throws {
        defer { window.close() }
        let kit = try TutorKit(FakeGemini())
        for (index, section) in SettingsSection.allCases.enumerated() {
            var deck = SettingsDeck()
            if index % 2 == 1 { deck.style = CardStyle(card: RGB(0x4A4436), font: RGB(0xD9A66B), typeface: .sans) }
            let card = SettingsCard(section: section, deck: deck.deck, key: kit.key, isStudying: false, room: 700)
                .environment(kit.store).environment(\.tutor, kit.tutor).defaultAppStorage(kit.settings).padding(30)
            #expect(try await Snapshot.draw(card, CGSize(width: 730, height: 780), scheme, name: "deck-\(section)").colors > 4)
        }
        let written = SettingsCard(section: .prompt, deck: SettingsDeck().deck, key: kit.key, isStudying: false, isEditing: true, room: 700)
            .environment(kit.store).environment(\.tutor, kit.tutor).defaultAppStorage(kit.settings).padding(30)
        #expect(try await Snapshot.draw(written, CGSize(width: 730, height: 780), scheme, name: "deck-prompt-written").colors > 4)
    }
}
