import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

/// Types on a card in a window, with the same key events a keyboard sends.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct TypingTests {
    private enum Key: String {
        case enter = "\r", backspace = "\u{7F}", tab = "\t", escape = "\u{1B}"
        case up = "\u{F700}", down = "\u{F701}", left = "\u{F702}", right = "\u{F703}"

        var code: UInt16 {
            switch self {
            case .enter: 36
            case .backspace: 51
            case .tab: 48
            case .escape: 53
            case .up: 126
            case .down: 125
            case .left: 123
            case .right: 124
            }
        }
    }

    private struct Desk: View {
        let editor: PageEditor
        let deck: Deck

        var body: some View {
            ZStack {
                Flashcard(card: deck.cards[0], deck: deck, isFlipped: editor.side == .back, room: 700, editor: editor)
                    .frame(maxWidth: 576, maxHeight: 700)
                if let equation = editor.equation {
                    EquationPanel(equation: equation, editor: editor, palette: StudyPalette(card: CardPalette(deck.style, .light)), window: CGSize(width: 800, height: 800))
                        .id(equation.id)
                }
                if let menu = editor.shownMenu {
                    SlashMenuView(menu: menu, editor: editor, palette: StudyPalette(card: CardPalette(deck.style, .light)), window: CGSize(width: 800, height: 800))
                        .id(menu.id)
                }
            }
            .frame(width: 800, height: 800)
            .overlay { PictureBar(editor: editor, palette: StudyPalette(card: CardPalette(deck.style, .light))) }
            .environment(\.pictures, editor.pictures)
        }
    }

    /// Shows a caret and takes clicks without having to come to the front. A window that isn't a panel gets no
    /// clicks while the app is in the background.
    private final class KeyWindow: NSPanel {
        override var isKeyWindow: Bool { true }
        /// Leaves the keyboard with whatever else is being typed in.
        override var canBecomeKey: Bool { false }
    }

    private let editor: PageEditor
    /// Those in other files close it too.
    let window: NSWindow

    init() async throws {
        FontLibrary.registerBundledFonts()
        let card = Card(dueOn: .now)
        editor = PageEditor(card, side: .front)
        window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 800), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Desk(editor: editor, deck: Deck(title: "Deck", cards: [card])))
        window.orderBack(nil)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        try await settle()
        // As the app starts, it can take longer for there to be anything to type in.
        for _ in 0..<100 where !(window.firstResponder is BlockTextView) { try await settle() }
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(120)) }

    private func press(_ characters: String, code: UInt16 = 0, _ modifiers: NSEvent.ModifierFlags = []) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        )!
        if modifiers.contains(.command), window.performKeyEquivalent(with: event) { return }
        window.sendEvent(event)
    }

    private func press(_ keys: Key..., modifiers: NSEvent.ModifierFlags = []) {
        for key in keys { press(key.rawValue, code: key.code, modifiers) }
    }

    /// Without a pause, so faster than the screen can follow.
    private func type(_ text: String) {
        for letter in text { letter == "\n" ? press(.enter) : press(String(letter)) }
    }

    /// As the Edit menu does.
    private func undo() { NSApp.sendAction(Selector(("undo:")), to: window.firstResponder, from: nil) }
    private func redo() { NSApp.sendAction(Selector(("redo:")), to: window.firstResponder, from: nil) }

    private var outline: [String] { editor.page.blocks.map { "\($0.kind) \($0.text.string)" } }

    /// The text views show what the page holds, and the caret is where the page has it.
    private func expectViewsToMatch(_ location: SourceLocation = #_sourceLocation) throws {
        func views(in view: NSView) -> [BlockTextView] {
            (view as? BlockTextView).map { [$0] } ?? view.subviews.flatMap(views)
        }
        let shown = Dictionary(uniqueKeysWithValues: views(in: try #require(window.contentView)).map { ($0.id, $0) })
        #expect(shown.count == editor.page.blocks.count, sourceLocation: location)
        for block in editor.page.blocks { #expect(shown[block.id]?.written == block.text, sourceLocation: location) }
        let focused = try #require(window.firstResponder as? BlockTextView, sourceLocation: location)
        #expect(focused.id == editor.page.focus && focused.selection == editor.page.selection, sourceLocation: location)
    }

    @Test func fastTypingGoesToTheNewLine() async throws {
        defer { window.close() }
        type("One\nTwo\nThree")
        #expect(outline == ["title One", "body Two", "body Three"])
        try await settle()
        try expectViewsToMatch()
        type("!")
        #expect(outline.last == "body Three!")
    }

    @Test func menuOpensNarrowsAndChooses() async throws {
        defer { window.close() }
        type("One\n")
        try await settle()
        type("/")
        #expect(editor.menu?.commands == EditorCommand.offered(inTitle: false))
        type("sub")
        #expect(editor.menu?.commands == [.subtitle])
        try await settle()
        #expect(editor.menuFrame.width > 200)
        press(.enter)
        type("Two")
        #expect(outline == ["title One", "subtitle Two"] && editor.menu == nil)
        try await settle()
        try expectViewsToMatch()
        #expect(editor.menuFrame == .zero)

        type(" and/or /zzz")
        #expect(editor.menu == nil)
        #expect(outline.last == "subtitle Two and/or /zzz")
    }

    /// The line it's on isn't there yet when the `/` is typed.
    @Test func menuOpensOnALineThatIsStillArriving() async throws {
        defer { window.close() }
        type("One\n/")
        #expect(editor.menu != nil)
        try await settle()
        #expect(editor.menu?.anchor.height == CGFloat(PageStyle.body.lineHeight))
        #expect(editor.menuFrame.width > 200)
        press(.enter)
        type("\n- a")
        #expect(outline == ["title One", "subtitle ", "bullet a"])
    }

    /// It springs a little past its size and back. The middle of the edge nearest the `/` stays still, which is
    /// the bottom one on a full card.
    @Test(arguments: [false, true])
    func menuSpringsOpenInPlace(isAbove: Bool) async throws {
        defer { window.close() }
        if isAbove {
            type(String(repeating: "Line\n", count: 25))
            try await Task.sleep(for: .milliseconds(600))
        }
        type("/")
        var frames: [CGRect] = []
        for _ in 0..<150 {
            try await Task.sleep(for: .milliseconds(4))
            if editor.menuFrame != .zero { frames.append(editor.menuFrame) }
        }
        let last = try #require(frames.last)
        let line = try #require(editor.frames[editor.page.focus])
        #expect(isAbove == (last.minY < line.minY))
        #expect(frames.allSatisfy { abs($0.midX - last.midX) < 0.5 })
        #expect(frames.allSatisfy { isAbove ? abs($0.maxY - last.maxY) < 0.5 : abs($0.minY - last.minY) < 0.5 })
        #expect(abs(last.width - 245) < 0.1)
        let widest = try #require(frames.map(\.width).max())
        #expect((246...249).contains(widest))
    }

    /// Waits for the menu to stop moving.
    private func settleMenu() async throws {
        var last = CGRect.zero
        while last == .zero || last != editor.menuFrame {
            last = editor.menuFrame
            try await Task.sleep(for: .milliseconds(200))
        }
    }

    /// The menu's first four rows, as they're drawn right now.
    private func drawnRows() throws -> NSBitmapImageRep {
        let view = try #require(window.contentView)
        let rows = CGRect(x: editor.menuFrame.minX + 10, y: editor.menuFrame.minY + 10, width: 225, height: 128)
        let area = view.isFlipped ? rows : CGRect(x: rows.minX, y: view.bounds.height - rows.maxY, width: rows.width, height: rows.height)
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: area))
        view.cacheDisplay(in: area, to: image)
        return image
    }

    /// How much of one picture isn't the same in the other, from 0 to 1.
    private func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
        var changed = 0
        for y in 0..<a.pixelsHigh {
            for x in 0..<a.pixelsWide {
                let (one, other) = (a.colorAt(x: x, y: y), b.colorAt(x: x, y: y))
                if abs((one?.brightnessComponent ?? 0) - (other?.brightnessComponent ?? 0)) > 0.2 { changed += 1 }
            }
        }
        return Double(changed) / Double(a.pixelsHigh * a.pixelsWide)
    }

    /// Only the menu's height springs. Commands that slid to their new places would cross over the ones just added.
    @Test func menuNamesChangeAtOnce() async throws {
        defer { window.close() }
        // The line below lifts this one, so the menu has room to open under it. Above, its rows move with its top.
        type("One\n\nThree")
        try await settle()
        press(.up)
        var line = CGRect.zero
        while line == .zero || line != editor.frames[editor.page.focus] {
            line = editor.frames[editor.page.focus] ?? .zero
            try await Task.sleep(for: .milliseconds(200))
        }
        type("/")
        try #require(outline == ["title One", "body /", "body Three"])
        try await settleMenu()
        #expect(editor.menuFrame.minY > line.minY)
        type("sep")
        try await settleMenu()
        let few = editor.menuFrame.height, filtered = try drawnRows()
        press(.backspace, .backspace, .backspace)
        while editor.menuFrame.height < few + 5 { try await Task.sleep(for: .milliseconds(4)) }
        let height = editor.menuFrame.height, moving = try drawnRows()
        try await settleMenu()
        let settled = try drawnRows()
        #expect(height < editor.menuFrame.height - 5)
        #expect(difference(filtered, settled) > 0.02)
        #expect(difference(moving, settled) < 0.005)
    }

    @Test func menuFollowsTheArrowsAndClosesOnEscape() async throws {
        defer { window.close() }
        type("/")
        press(.down, .down, .up)
        #expect(editor.menu?.selected == 1)
        press(.escape)
        #expect(editor.menu == nil && outline == ["title /"])
        press(.backspace)
        type("/")
        press(.up)
        #expect(editor.menu?.selected == EditorCommand.offered(inTitle: true).count - 1)
        press(.backspace)
        #expect(editor.menu == nil && outline == ["title "])
        try await settle()
        try expectViewsToMatch()
    }

    @Test func listsIndentAndEnd() async throws {
        defer { window.close() }
        type("Q\n- one\n")
        press(.tab)
        type("two\n")
        #expect(editor.page.blocks.map(\.level) == [0, 0, 1, 1])
        press(.backspace)
        type("three")
        #expect(outline == ["title Q", "bullet one", "bullet two", "body three"])
        try await settle()
        try expectViewsToMatch()
    }

    @Test func backspaceTakesBackAShortcut() async throws {
        defer { window.close() }
        type("Q\n## ")
        #expect(outline == ["title Q", "subtitle "])
        press(.backspace)
        #expect(outline == ["title Q", "body ## "])
        type("a")
        #expect(outline == ["title Q", "body ## a"])
        try await settle()
        try expectViewsToMatch()
    }

    @Test func wordsAreStyledAsTheyAreTyped() async throws {
        defer { window.close() }
        type("a **b** c ")
        press("i", .command)
        type("d")
        #expect(editor.page.block.text.runs == [
            .init(text: "a "), .init(text: "b", styles: .bold), .init(text: " c "), .init(text: "d", styles: .italic)
        ])
        type(" `e` f")
        #expect(editor.page.block.text.string == "a b c d e f")
        try await settle()
        try expectViewsToMatch()
    }

    @Test func arrowsCrossFromBlockToBlock() async throws {
        defer { window.close() }
        type("One\nTwo\nThree")
        try await settle()
        press(.up)
        #expect(editor.page.index == 1)
        press(.up)
        #expect(editor.page.index == 0)
        press(.down, .down)
        #expect(editor.page.index == 2)
        #expect(editor.page.selection.lowerBound >= 4)
        for _ in 0..<6 { press(.left) }
        #expect(editor.page.index == 1 && editor.page.selection == 3..<3)
        press(.right)
        #expect(editor.page.index == 2 && editor.page.selection == 0..<0)
        press(.backspace)
        #expect(outline == ["title One", "body TwoThree"])
        try await settle()
        try expectViewsToMatch()
    }

    @Test func arrowsStopOnSeparators() async throws {
        defer { window.close() }
        type("One\n/heavy\nTwo")
        #expect(outline == ["title One", "separator ", "body Two"])
        try await settle()
        try expectViewsToMatch()
        press(.up)
        #expect(editor.page.index == 1)
        try expectViewsToMatch()
        press(.up)
        // About as far across, though not as many letters in, as the title's are bigger.
        #expect(editor.page.index == 0 && editor.page.selection.lowerBound > 0)
        press(.down, .down)
        #expect(editor.page.index == 2 && editor.page.selection.lowerBound >= 2)
        for _ in 0..<editor.page.selection.lowerBound { press(.left) }
        press(.left)
        #expect(editor.page.index == 1)
        press(.left)
        #expect(editor.page.index == 0 && editor.page.selection == 3..<3)
        press(.right)
        #expect(editor.page.index == 1)
        press(.right)
        #expect(editor.page.index == 2 && editor.page.selection == 0..<0)
        press(.backspace)
        #expect(outline == ["title One", "body Two"])
        undo()
        #expect(outline == ["title One", "separator ", "body Two"])
        try await settle()
        try expectViewsToMatch()
    }

    @Test func aNewSeparatorIsSelected() async throws {
        defer { window.close() }
        type("One\nTwo\n/sep")
        press(.enter)
        #expect(outline == ["title One", "body Two", "separator "] && editor.page.index == 2)
        try await settle()
        try expectViewsToMatch()
        press(.enter)
        #expect(outline == ["title One", "body Two", "separator ", "body "] && editor.page.index == 3)
        try await settle()
        press(.backspace)
        try await settle()
        try expectViewsToMatch()
        // Neither of these can go in the separator itself.
        press(.enter, modifiers: .shift)
        press(.backspace)
        try await settle()
        type("Three")
        #expect(outline == ["title One", "body Two", "separator ", "body Three"])
        try await settle()
        try expectViewsToMatch()
        press(.up)
        press(.backspace)
        #expect(outline == ["title One", "body Two", "body Three"])
        #expect(editor.page.index == 1 && editor.page.selection == 3..<3)
        undo()
        #expect(outline == ["title One", "body Two", "separator ", "body Three"] && editor.page.index == 2)
        try await settle()
        try expectViewsToMatch()
    }

    /// Anywhere on its background, and by its dots.
    @Test func aClickSelectsASeparator() async throws {
        defer { window.close() }
        type("One\n/sep\nTwo")
        try await getReadyToClick()
        let line = try frame(1)
        for (x, y) in [(line.midX, line.midY), (line.midX, line.midY - 9), (line.minX + 3, line.midY + 9), (line.minX - 21, line.midY)] {
            press(.down, .down)
            #expect(editor.page.index == 2)
            try await click(x, y)
            #expect(outline == ["title One", "separator ", "body Two"] && editor.page.index == 1, "at \(x), \(y)")
            try expectViewsToMatch()
        }
        press(.backspace)
        #expect(outline == ["title One", "body Two"] && editor.page.index == 0)
        try await settle()
        try expectViewsToMatch()
    }

    /// Chooses something from the Edit menu, if it would be there to choose.
    private func edit(_ action: Selector) {
        let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
        guard let view = window.firstResponder as? BlockTextView, view.validateUserInterfaceItem(item) else { return }
        NSApp.sendAction(action, to: view, from: nil)
    }

    @Test func aSelectedImageIsCutAndPasted() async throws {
        defer { window.close() }
        type("One")
        pasteImage(60, 30)
        let board = TestBoard()
        editor.board = board.board
        // The image's own view takes the command, so it has to be there.
        try await settle()
        edit(#selector(NSText.cut(_:)))
        #expect(outline == ["title One"])
        try await settle()
        edit(#selector(NSText.paste(_:)))
        #expect(outline == ["title One", "image "] && editor.page.block.picture?.width == 60)
        withExtendedLifetime(board) {}
    }

    /// Pastes from a clipboard of its own, never the learner's.
    private func pasteImage(_ width: Int, _ height: Int) {
        let board = TestBoard([.png: TestImage.data(width, height)])
        editor.board = board.board
        withExtendedLifetime(board) { edit(#selector(NSText.paste(_:))) }
    }

    @Test func anImageIsSelectedAndResizedWithClicks() async throws {
        defer { window.close() }
        type("One")
        pasteImage(600, 600)
        type("Two")
        try await getReadyToClick()
        let fit = try frame(1)
        #expect(abs(fit.height - fit.width / 2) < 1 && editor.barFrame == .zero)

        // Beside the image counts too.
        try await click(fit.minX + 10, fit.midY)
        #expect(editor.page.index == 1)
        try expectViewsToMatch()
        let bar = editor.barFrame
        #expect(fit.contains(bar) && abs(bar.midX - fit.midX) < 1)
        // Fill, Fit and Large, from left to right.
        try await click(bar.maxX - 20, bar.midY)
        #expect(editor.page.block.picture?.size == .large)
        let large = try frame(1)
        #expect(abs(large.height - large.width) < 1)
        #expect(large.contains(editor.barFrame) && large.maxY - editor.barFrame.maxY < 20)
        try await click(editor.barFrame.minX + 20, editor.barFrame.midY)
        #expect(editor.page.block.picture?.size == .fill)
        try expectViewsToMatch()

        press(.down)
        #expect(editor.page.index == 2)
        press(.up)
        #expect(editor.page.index == 1)
        press(.backspace)
        #expect(outline == ["title One", "body Two"])
        try await settle()
        try expectViewsToMatch()
        #expect(editor.barFrame == .zero)
        undo()
        try await settle()
        #expect(outline == ["title One", "image ", "body Two"])
        try expectViewsToMatch()
    }

    @Test func anImageIsDraggedLikeAnyBlock() async throws {
        defer { window.close() }
        type("One")
        pasteImage(600, 300)
        type("Two\nThree")
        try await getReadyToClick()
        try await pickUp(1, holdAt: try frame(3).maxY + 200)
        #expect(editor.selectedPicture == nil)
        try await letGo(at: try frame(3).maxY + 200)
        #expect(outline == ["title One", "body Two", "body Three", "image "])
        try expectViewsToMatch()
    }

    @Test func codeKeepsReturnAndTabUntilCommandReturn() async throws {
        defer { window.close() }
        type("```")
        try await settle()
        type("if x\n")
        press(.tab)
        type("y")
        press("\r", code: 36, .command)
        type("after")
        #expect(outline == ["title ", "code if x\n    y", "body after"])
        try await settle()
        try expectViewsToMatch()
    }

    /// The caret has to stay in sight in code wider than the card, and on a page taller than it.
    @Test(arguments: ["```" + String(repeating: "wide ", count: 40), String(repeating: "tall\n", count: 40)])
    func scrollsToTheCaret(text: String) async throws {
        defer { window.close() }
        type(text)
        try await settle()
        type("end")
        try await Task.sleep(for: .milliseconds(500))
        let view = try #require(window.firstResponder as? BlockTextView)
        let caret = view.frameInHost(of: editor.page.selection.lowerBound).offsetBy(dx: -view.frame.minX, dy: -view.frame.minY)
        let scroll = try #require(view.enclosingScrollView)
        let shown = view.convert(scroll.contentView.bounds, from: scroll.contentView).insetBy(dx: -1, dy: -1)
        #expect(shown.minX <= caret.minX && caret.minX <= shown.maxX)
        #expect(shown.minY <= caret.minY && caret.maxY <= shown.maxY, "\(caret) in \(shown)")
    }

    /// The caret slides to follow a letter that's already there, and is put straight onto a new line.
    @Test func caretGlidesAlongItsLine() async throws {
        defer { window.close() }
        func caret() throws -> (layer: CALayer, frame: CGRect, glides: Int) {
            let view = try #require(window.firstResponder as? BlockTextView)
            let caret = try #require(view.subviews.first { $0 is NSTextInsertionIndicator })
            let layer = try #require(caret.layer)
            let glides = (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) as? CASpringAnimation }
            return (layer, caret.frame, glides.count)
        }
        type("One")
        try await Task.sleep(for: .seconds(1))
        let before = try caret()
        #expect(before.glides == 0)
        // The app's last event may be a click from another test, and a caret that a click has moved doesn't glide.
        while [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(NSApp.currentEvent?.type) {
            NSApp.postEvent(try #require(NSEvent.otherEvent(
                with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0
            )), atStart: false)
            try await Task.sleep(for: .milliseconds(20))
        }
        type(" ")
        let after = try caret()
        #expect(after.glides == 1)
        #expect(after.frame.minX > before.frame.minX)
        try await Task.sleep(for: .milliseconds(30))
        let midway = try #require(after.layer.presentation()).frame.minX
        #expect(before.frame.minX < midway && midway < after.frame.minX)

        type("\n")
        try await settle()
        #expect(try caret().glides == 0)
    }

    /// Does something with the mouse at a point, measured from the window's top left. It goes through the event
    /// queue, as the real thing does.
    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws {
        let height = try #require(window.contentView).frame.height
        NSApp.postEvent(try #require(NSEvent.mouseEvent(
            with: type, location: CGPoint(x: x, y: height - y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1
        )), atStart: false)
    }

    private func click(_ x: CGFloat, _ y: CGFloat) async throws {
        try mouse(.leftMouseDown, x, y)
        try mouse(.leftMouseUp, x, y)
        try await Task.sleep(for: .milliseconds(500))
    }

    /// Picks up a block by the dots beside it and holds it with the pointer at a height in the window.
    private func pickUp(_ index: Int, holdAt end: CGFloat) async throws {
        let frame = try frame(index)
        let x = editor.viewport.minX - 21, start = frame.minY + min(12, frame.height / 2)
        // The pointer itself stays where it is, so the page has to be told.
        editor.hover(at: CGPoint(x: x, y: start))
        try await Task.sleep(for: .milliseconds(250))
        try mouse(.leftMouseDown, x, start)
        for step in 1...8 {
            try mouse(.leftMouseDragged, x, start + (end - start) * CGFloat(step) / 8)
            try await Task.sleep(for: .milliseconds(16))
        }
    }

    private func letGo(at y: CGFloat) async throws {
        try mouse(.leftMouseUp, editor.viewport.minX - 21, y)
        try await Task.sleep(for: .milliseconds(500))
    }

    /// Waits for the page to be still. The window's first click only brings it to life, so that one goes beside the card.
    private func getReadyToClick() async throws {
        try await Task.sleep(for: .milliseconds(500))
        try await click(20, 400)
    }

    private func frame(_ index: Int) throws -> CGRect { try #require(editor.frames[editor.page.blocks[index].id]) }

    @Test(arguments: [false, true])
    func clickBesideAGapStartsALineThere(isOnTheRight: Bool) async throws {
        defer { window.close() }
        type("One\n```two")
        try await getReadyToClick()
        let x = isOnTheRight ? editor.viewport.maxX + 18 : editor.viewport.minX - 18
        try await click(x, try frame(0).maxY + 5)
        #expect(outline == ["title One", "body ", "code two"])
        #expect(editor.page.index == 1)
        try expectViewsToMatch()
        type("new")
        #expect(outline == ["title One", "body new", "code two"])
        // Beside a line, the caret goes in it.
        try await click(x, try frame(0).midY)
        #expect(editor.page.blocks.count == 3 && editor.page.index == 0)
        #expect(editor.page.selection.lowerBound == (isOnTheRight ? 3 : 0))
        undo()
        undo()
        #expect(outline == ["title One", "code two"])
    }

    @Test func blocksAreDraggedIntoAnotherOrder() async throws {
        defer { window.close() }
        type("One\nTwo\n- Three\n/sep\n```four")
        #expect(outline == ["title One", "body Two", "bullet Three", "separator ", "code four"])
        try await getReadyToClick()
        let focus = editor.page.focus
        let below = try frame(2).maxY - 8
        try await pickUp(1, holdAt: below)
        #expect(editor.drag?.index == 2)
        try await Task.sleep(for: .milliseconds(400))
        // Holds still under a pointer that does, once the others have made room.
        #expect(abs(try #require(editor.frames[editor.page.blocks[1].id]).minY + 12 - below) < 1)
        try await letGo(at: below)
        #expect(editor.drag == nil)
        let moved = ["title One", "bullet Three", "body Two", "separator ", "code four"]
        #expect(outline == moved && editor.page.focus == focus)
        try expectViewsToMatch()
        type("!")
        #expect(outline.last == "code four!")
        undo()
        undo()
        #expect(outline == ["title One", "body Two", "bullet Three", "separator ", "code four"])
        try await Task.sleep(for: .milliseconds(500))
        try expectViewsToMatch()

        // The code, which has the caret in it, and a separator. Neither goes above the title.
        let top = try frame(0).minY
        try await pickUp(4, holdAt: top)
        try await letGo(at: top)
        #expect(outline.prefix(2) == ["title One", "code four"] && editor.page.index == 1)
        try await pickUp(4, holdAt: top)
        try await letGo(at: top)
        #expect(outline.prefix(2) == ["title One", "separator "])
        try expectViewsToMatch()

        // The title has no dots to drag it by.
        try await pickUp(0, holdAt: try frame(3).midY)
        #expect(editor.drag == nil)
        try await letGo(at: try frame(3).midY)
        #expect(outline.prefix(2) == ["title One", "separator "])
    }

    /// It's shown as the title while it's held there, and the old title as Body.
    @Test func aBlockDroppedOnTheTitleReplacesIt() async throws {
        defer { window.close() }
        type("A question that goes on for long enough to need a second line\nTwo\n- Three\n```four")
        try await getReadyToClick()
        let before = outline, top = try frame(0).minY + 14
        try await pickUp(2, holdAt: top)
        try await Task.sleep(for: .milliseconds(400))
        #expect(editor.arranged.map(\.kind) == [.title, .body, .body, .code])
        try await letGo(at: top)
        #expect(outline == ["title Three", "body " + before[0].dropFirst(6), "body Two", "code four"])
        try expectViewsToMatch()
        undo()
        #expect(outline == before)
        try await Task.sleep(for: .milliseconds(500))
        try expectViewsToMatch()

        // Held there, then taken away again.
        let bottom = try frame(3).maxY
        try await pickUp(1, holdAt: top)
        for y in [top, bottom] { try mouse(.leftMouseDragged, editor.viewport.minX - 21, y) }
        try await Task.sleep(for: .milliseconds(300))
        try await letGo(at: bottom)
        #expect(outline == [before[0], before[2], before[3], before[1]])
        try expectViewsToMatch()
    }

    @Test func anEmptyTitleGivesItsPlaceToTheLineBelow() async throws {
        defer { window.close() }
        type("One\nTwo\n```x")
        try await settle()
        press(.up, .up)
        for _ in 0..<3 { press(.left) }
        press(.enter)
        #expect(outline == ["title ", "body One", "body Two", "code x"] && editor.page.index == 1)
        try await Task.sleep(for: .milliseconds(400))
        press(.up)
        press(.backspace)
        #expect(outline == ["title One", "body Two", "code x"] && editor.page.selection == 0..<0)
        try await settle()
        try expectViewsToMatch()
        type("!")
        #expect(outline.first == "title !One")
    }

    /// Held near the bottom of a page that doesn't fit, a block goes on to the end of it.
    @Test func draggingABlockScrollsTheCard() async throws {
        defer { window.close() }
        type("One" + String(repeating: "\nMore", count: 30))
        try await getReadyToClick()
        press(.up)
        for _ in 0..<30 { press(.up) }
        try await Task.sleep(for: .milliseconds(600))
        #expect(!editor.fits && editor.page.index == 0)
        let bottom = editor.viewport.maxY - 2
        try await pickUp(1, holdAt: bottom)
        try await Task.sleep(for: .milliseconds(1800))
        #expect(editor.drag?.index == 30)
        let id = editor.page.blocks[1].id
        try await letGo(at: bottom)
        #expect(editor.page.blocks.last?.id == id && editor.page.index == 0)
        try expectViewsToMatch()
    }

    private enum Leaving: CaseIterable { case topOfCard, bottomOfCard, besideALine, inText, arrow }

    /// A line made by a click, and left with nothing on it, doesn't stay.
    @Test(arguments: Leaving.allCases)
    private func aBlankLineFromAClickGoesWhenTheCaretLeaves(by way: Leaving) async throws {
        defer { window.close() }
        type("One\nTwo\nThree")
        try await getReadyToClick()
        let side = editor.viewport.minX - 18
        try await click(side, try frame(0).maxY + 5)
        #expect(outline == ["title One", "body ", "body Two", "body Three"])
        let lines = ["title One", "body Two", "body Three"]
        switch way {
        case .topOfCard:
            try await click(400, editor.viewport.minY - 40)
            #expect(outline == lines && editor.page.index == 0)
        case .bottomOfCard:
            try await click(400, editor.viewport.maxY + 20)
            #expect(outline == lines + ["body "] && editor.page.index == 3)
        case .besideALine:
            try await click(side, try frame(3).midY)
            #expect(outline == lines && editor.page.index == 2 && editor.page.selection == 0..<0)
        case .inText:
            // The text moves up as the line goes, which mustn't select any of it.
            try await click(try frame(3).minX + 200, try frame(3).midY)
            #expect(outline == lines && editor.page.index == 2 && editor.page.selection == 5..<5)
        case .arrow:
            press(.down)
            try await settle()
            #expect(outline == lines && editor.page.index == 1)
        }
        try expectViewsToMatch()
        // The line that went isn't a step to undo.
        if editor.page.blocks.count > lines.count {
            undo()
            #expect(outline == lines)
        }
        undo()
        #expect(outline == ["title One", "body Two", "body "])
    }

    @Test func aLineFromAClickStaysOnceItIsUsed() async throws {
        defer { window.close() }
        type("One\nTwo")
        try await getReadyToClick()
        let side = editor.viewport.minX - 18
        try await click(side, try frame(0).maxY + 5)
        press(.enter)
        press(.down)
        #expect(outline == ["title One", "body ", "body ", "body Two"])
        undo()
        undo()
        #expect(outline == ["title One", "body Two"])

        try await click(side, try frame(0).maxY + 5)
        type("new")
        press(.down)
        #expect(outline == ["title One", "body new", "body Two"])
        #expect(editor.finished().count == 3)
        try await settle()
        try await click(side, try frame(0).maxY + 5)
        #expect(editor.page.blocks.count == 4)
        #expect(editor.finished().map(\.text.string) == ["One", "new", "Two"])
    }

    @Test(arguments: [0, 40])
    func clickAtTheTopIsOnTheTitleAndAtTheBottomStartsALine(lines: Int) async throws {
        defer { window.close() }
        type("One" + String(repeating: "\nMore", count: lines))
        try await getReadyToClick()
        let count = lines + 1
        // On the word "Question", between it and the text, and right at the edge.
        for (part, y) in [editor.viewport.minY - 40, editor.viewport.minY - 16, editor.viewport.minY - 56].enumerated() {
            try await click(editor.viewport.minX + 90, y)
            #expect(editor.page.blocks.count == count && editor.page.index == 0 && editor.page.selection == 3..<3, "click \(part)")
            try expectViewsToMatch()
        }
        try await click(400, editor.viewport.maxY + 20)
        #expect(editor.page.blocks.count == count + 1 && editor.page.index == count)
        try expectViewsToMatch()
        // The line it made is still blank, so there's no need for another.
        try await click(400, editor.viewport.maxY + 20)
        #expect(editor.page.blocks.count == count + 1)
    }

    /// A short side is as tall as the other one, so there's a lot of empty card under its text.
    @Test func clickOnTheEmptyCardUnderAShortPageStartsALine() async throws {
        defer { window.close() }
        var card = Card(dueOn: .now)
        card[.back] = (0..<12).map { Block(.body, "Line \($0)") }
        window.contentView = NSHostingView(rootView: Desk(editor: editor, deck: Deck(title: "Deck", cards: [card])))
        try await settle()
        type("One")
        try await getReadyToClick()
        #expect(editor.viewport.height > 300)
        try await click(editor.viewport.midX, editor.viewport.maxY - 60)
        #expect(outline == ["title One", "body "] && editor.page.index == 1)
        try expectViewsToMatch()
    }

    @Test func undoGoesWordByWord() async throws {
        defer { window.close() }
        type("one two")
        undo()
        #expect(outline == ["title one "])
        undo()
        #expect(outline == ["title "])
        redo()
        redo()
        #expect(outline == ["title one two"])
        type("\n")
        undo()
        #expect(outline == ["title one two"])
        try await settle()
        try expectViewsToMatch()
    }

    @Test func shiftReturnStaysInTheBlock() async throws {
        defer { window.close() }
        type("a")
        press(.enter, modifiers: .shift)
        type("b")
        #expect(outline == ["title a\nb"])
        try await settle()
        try expectViewsToMatch()
    }

    @Test func escapeFinishes() async throws {
        defer { window.close() }
        var hasFinished = false
        editor.finish = { hasFinished = true }
        press(.escape)
        #expect(hasFinished)
    }
    @Test(arguments: ["bold", "italics"])
    func bodyGoesBackToPlainTextMidSentence(style: String) async throws {
        defer { window.close() }
        type("One /\(style)\n")
        try await settle()
        type("two ")
        for line in ["title", "body"] {
            type("/body")
            #expect(editor.menu?.commands == [.body])
            press(.enter)
            try await settle()
            type("three four")
            #expect(outline.last == "\(line) \(line == "title" ? "One " : "")two three four")
            #expect(editor.page.block.text.runs.last == .init(text: "three four"))
            #expect(editor.page.block.text.runs.contains(.init(text: "two ", styles: style == "bold" ? .bold : .italic)))
            try await settle()
            try expectViewsToMatch()
            guard line == "title" else { return }
            type("\n/\(style)\ntwo ")
        }
    }

    @Test func deletingBackToAMatchOpensTheMenuAgain() async throws {
        defer { window.close() }
        type("One\nso /blick")
        #expect(editor.menu == nil)
        press(.backspace, .backspace)
        #expect(editor.menu == nil)
        press(.backspace)
        #expect(editor.menu?.commands == [.block])
        try await settle()
        // Where it was, and a click on it doesn't count as leaving the card.
        #expect(editor.menuFrame.width > 200)
        type("x")
        #expect(editor.menu == nil && editor.menuFrame == .zero)
        for _ in 0..<3 { press(.backspace) }
        #expect(editor.menu?.commands == EditorCommand.offered(inTitle: false))
        type("wrong")
        #expect(editor.menu == nil)
        for _ in 0..<5 { press(.backspace) }
        #expect(editor.menu?.commands == EditorCommand.offered(inTitle: false))
        type("foc")
        press(.enter)
        #expect(outline == ["title One", "body so "] && editor.page.block.decoration == .focus)
        try await settle()
        try expectViewsToMatch()
    }

    @Test func aMenuClosedOnPurposeStaysClosed() async throws {
        defer { window.close() }
        type("One\n/bl")
        press(.escape)
        type("x")
        press(.backspace, .backspace)
        #expect(outline.last == "body /b" && editor.menu == nil)

        // The `/` that didn't match is gone, and then the caret has been elsewhere.
        press(.backspace, .backspace)
        type("/zz")
        for _ in 0..<3 { press(.backspace) }
        type("b")
        #expect(outline.last == "body b" && editor.menu == nil)
        press(.backspace)
        type("/blz")
        try await settle()
        press(.up, .down)
        press(.backspace)
        #expect(outline.last?.hasPrefix("body /") == true && editor.menu == nil)
    }

    // MARK: Selected blocks

    private var selected: Range<Int>? { editor.page.selectedBlocks }

    private func drag(from start: CGPoint, to end: CGPoint, letsGo: Bool = true) async throws {
        try mouse(.leftMouseDown, start.x, start.y)
        for step in 1...8 {
            let part = CGFloat(step) / 8
            try mouse(.leftMouseDragged, start.x + (end.x - start.x) * part, start.y + (end.y - start.y) * part)
            try await Task.sleep(for: .milliseconds(30))
        }
        if letsGo {
            try mouse(.leftMouseUp, end.x, end.y)
            try await Task.sleep(for: .milliseconds(300))
        }
    }

    @Test func draggingOutOfALineSelectsWholeBlocks() async throws {
        defer { window.close() }
        type("One\nTwo two\nThree\nFour")
        try await getReadyToClick()
        let two = try frame(1), four = try frame(3), start = CGPoint(x: two.minX + 20, y: two.midY)
        // Inside its line, it's text that's selected.
        try await drag(from: start, to: CGPoint(x: two.minX + 50, y: two.midY))
        #expect(selected == nil && !editor.page.selection.isEmpty && editor.page.index == 1)
        try await drag(from: start, to: CGPoint(x: two.minX + 50, y: four.midY))
        #expect(selected == 1..<4 && editor.page.selection.isEmpty)
        try expectViewsToMatch()
        try await drag(from: start, to: CGPoint(x: two.minX + 50, y: try frame(0).midY))
        #expect(selected == 0..<2)
        // A click anywhere lets go of them.
        try await click(two.minX + 20, two.midY)
        #expect(selected == nil && editor.page.index == 1)
        try expectViewsToMatch()
        try await drag(from: start, to: CGPoint(x: two.minX + 50, y: four.midY))
        press(.backspace)
        #expect(outline == ["title One"] && selected == nil)
        try await settle()
        try expectViewsToMatch()
        undo()
        #expect(outline == ["title One", "body Two two", "body Three", "body Four"] && selected == 1..<4)
        try await settle()
        type("new")
        #expect(outline == ["title One", "body new"])
        try await settle()
        try expectViewsToMatch()
    }

    @Test func draggingBesideTheTextSelectsBlocks() async throws {
        defer { window.close() }
        type("One\nTwo\nThree\nFour")
        try await getReadyToClick()
        let x = editor.viewport.maxX + 18
        try await drag(from: CGPoint(x: x, y: try frame(2).midY), to: CGPoint(x: x - 200, y: try frame(1).midY))
        #expect(selected == 1..<3 && editor.page.head == editor.page.blocks[1].id && editor.band == nil)
        press(.escape)
        #expect(selected == nil && editor.page.blocks.count == 4)
        try expectViewsToMatch()
    }

    @Test func shiftReachesIntoOtherBlocks() async throws {
        defer { window.close() }
        type("One\nTwo\nThree\nFour")
        try await settle()
        press(.up, .up, .left)
        press(.down, modifiers: .shift)
        // First the rest of the line, then the blocks.
        #expect(selected == nil)
        for _ in 0..<2 where selected == nil { press(.down, modifiers: .shift) }
        #expect(selected == 1..<3)
        press(.down, modifiers: .shift)
        #expect(selected == 1..<4)
        press(.up, .up, .up, modifiers: .shift)
        #expect(selected == 0..<2)
        press(.down)
        #expect(selected == nil && editor.page.index == 1 && editor.page.selection == 3..<3)
        try expectViewsToMatch()

        window.firstResponder?.tryToPerform(#selector(NSResponder.selectAll(_:)), with: nil)
        #expect(selected == nil && editor.page.selection == 0..<3)
        window.firstResponder?.tryToPerform(#selector(NSResponder.selectAll(_:)), with: nil)
        #expect(selected == 0..<4)
        press(.backspace)
        #expect(outline == ["title "])
        try await settle()
        try expectViewsToMatch()
    }

    @Test func copiedBlocksComeBackAsTheyWere() async throws {
        defer { window.close() }
        let board = TestBoard()
        editor.board = board.board
        type("One\n- Two $x$\n```y")
        try await settle()
        for _ in 0..<3 where selected != 1..<3 { press(.up, modifiers: .shift) }
        #expect(selected == 1..<3)
        let copied = Array(editor.page.blocks[1..<3])
        NSApp.sendAction(#selector(NSText.cut(_:)), to: window.firstResponder, from: nil)
        #expect(outline == ["title One"] && board.board.string(forType: .string) == "- Two $x$\ny")
        try await settle()
        for _ in 0..<2 { NSApp.sendAction(#selector(NSText.paste(_:)), to: window.firstResponder, from: nil) }
        #expect(outline.count == 4 || outline.last?.contains("- Two $x$") == true)
        #expect(editor.page.blocks[1].kind == .bullet && editor.page.blocks[1].text == copied[0].text && editor.page.blocks[1].id != copied[0].id)
        try await settle()
        try expectViewsToMatch()
    }

    @Test func theMenuIsForAllOfTheSelectedBlocks() async throws {
        defer { window.close() }
        type("One\nTwo\nThree")
        try await settle()
        for _ in 0..<3 where selected != 1..<3 { press(.up, modifiers: .shift) }
        type("/")
        #expect(editor.menu?.commands == EditorCommand.forBlocks)
        try await settle()
        #expect(editor.menuFrame.width > 200)
        type("bul")
        #expect(editor.menu?.commands == [.bullet])
        // Letters that match nothing are left out, or they'd be written over the blocks.
        type("zz")
        press(.backspace)
        #expect(editor.menu?.commands == [.body, .bullet, .block, .bold].filter { $0.name.hasPrefix("Bu") } && outline.count == 3)
        press(.enter)
        #expect(outline == ["title One", "bullet Two", "bullet Three"] && selected == 1..<3 && editor.menu == nil)
        press(.tab)
        #expect(editor.page.blocks.map(\.level) == [0, 1, 1])
        press("b", .command)
        #expect(editor.page.blocks[2].text.runs == [.init(text: "Three", styles: .bold)])
        undo()
        #expect(editor.page.blocks[2].text.runs == [.init(text: "Three")] && selected == 1..<3)
    }

    @Test func theDotsMoveAllOfTheSelectedBlocks() async throws {
        defer { window.close() }
        type("One\nTwo\nThree\nFour\nFive")
        try await getReadyToClick()
        let two = try frame(1)
        try await drag(from: CGPoint(x: two.minX + 20, y: two.midY), to: CGPoint(x: two.minX + 20, y: try frame(2).midY))
        #expect(selected == 1..<3)
        let below = try frame(4).maxY + 60
        try await pickUp(2, holdAt: below)
        #expect(editor.drag?.ids.count == 2 && editor.drag?.index == 3)
        try await letGo(at: below)
        #expect(outline == ["title One", "body Four", "body Five", "body Two", "body Three"] && selected == 3..<5)
        try expectViewsToMatch()
    }

    @Test func aDragScrollsALongCardAndGoesOnSelecting() async throws {
        defer { window.close() }
        type("One" + (2...30).map { "\nLine \($0)" }.joined())
        try await getReadyToClick()
        press(.up, modifiers: .command)
        try await Task.sleep(for: .milliseconds(500))
        let two = try frame(1), start = CGPoint(x: two.minX + 20, y: two.midY)
        for x in [two.minX + 20, editor.viewport.maxX + 18] {
            let end = CGPoint(x: x, y: editor.viewport.maxY - 4)
            try await drag(from: CGPoint(x: x, y: start.y), to: end, letsGo: false)
            let reached = try #require(selected).upperBound
            try await Task.sleep(for: .milliseconds(600))
            #expect(try #require(selected).upperBound > reached + 2 && selected?.lowerBound == 1)
            try mouse(.leftMouseUp, end.x, end.y)
            try await settle()
            press(.escape)
            press(.up, modifiers: .command)
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    // MARK: Equations

    private var isWritingLatex: Bool { (window.firstResponder as? NSTextView)?.delegate is NSTextField }

    @Test func dollarsDrawAnEquationInTheLine() async throws {
        defer { window.close() }
        type("Is $x^2$ or $y$, big")
        #expect(editor.page.block.text.copied == "Is $x^2$ or $y$, big" && editor.page.block.text.length == 14)
        try await settle()
        try expectViewsToMatch()
        press(.left, .left, .left, .left, .left)
        #expect(editor.page.selection == 9..<9)
        press(.backspace)
        #expect(editor.page.block.text.copied == "Is $x^2$ or , big")
        try expectViewsToMatch()
        undo()
        undo()
        #expect(editor.page.block.text.hasEquation)
    }

    @Test func backspaceGivesBackTheDollars() async throws {
        defer { window.close() }
        type("$x$")
        #expect(editor.page.block.text.runs == [.equation("x")])
        press(.backspace)
        #expect(editor.page.block.text.runs == [.init(text: "$x$")])
        try await settle()
        try expectViewsToMatch()
    }

    @Test func theMenuAddsAnEquationToWriteInAPanel() async throws {
        defer { window.close() }
        type("One\nSo ")
        try await settle()
        type("/inline eq")
        press(.enter)
        #expect(editor.page.block.text.runs == [.init(text: "So "), .equation("")])
        #expect(editor.draft.last?.text.string == "So ")
        try await settle()
        #expect(isWritingLatex && editor.equationFrame.width > 200)
        type("\\frac{a}{b}")
        #expect(editor.page.block.text.runs == [.init(text: "So "), .equation("\\frac{a}{b}")])
        press(.enter)
        #expect(editor.equation == nil)
        type(" is")
        #expect(editor.page.block.text.copied == "So $\\frac{a}{b}$ is")
        try await settle()
        try expectViewsToMatch()
        #expect(editor.equationFrame == .zero)
        for _ in 0..<3 { undo() }
        #expect(outline == ["title One", "body So /inline eq"])
        redo()
        #expect(editor.page.block.text.copied == "So $\\frac{a}{b}$")
    }

    @Test func anEquationLeftEmptyGoesAway() async throws {
        defer { window.close() }
        type("a /inline eq")
        press(.enter)
        try await settle()
        press(.backspace)
        #expect(editor.equation == nil && editor.page.block.text.runs == [.init(text: "a ")])
        type("b")
        #expect(outline == ["title a b"])
        try await settle()
        try expectViewsToMatch()
    }

    @Test func clickOpensAnEquationAndAClickElsewhereClosesIt() async throws {
        defer { window.close() }
        type("$x+y+z$ one\nTwo")
        try await getReadyToClick()
        let title = try frame(0)
        try await click(title.minX + 20, title.midY)
        #expect(editor.equation?.latex == "x+y+z" && isWritingLatex)
        // The page keeps what can be drawn while the rest is typed.
        type("^{2")
        #expect(editor.equation?.latex == "x+y+z^{2" && editor.page.blocks[0].text.runs.first == .equation("x+y+z^"))
        type("}")
        #expect(editor.page.blocks[0].text.runs.first == .equation("x+y+z^{2}"))
        let two = try frame(1)
        try await click(two.minX + 200, two.midY)
        #expect(editor.equation == nil && editor.page.index == 1)
        #expect(outline == ["title x+y+z^{2} one", "body Two"])
        try expectViewsToMatch()
        undo()
        #expect(outline == ["title x+y+z one", "body Two"])
    }

    @Test func arrowsLeaveAnEquationOnEitherSide() async throws {
        defer { window.close() }
        type("a$x$b")
        #expect(!editor.page.block.text.hasEquation)
        for _ in 0..<5 { press(.backspace) }
        type("a $x$ b")
        for isBefore in [true, false] {
            editor.openEquation(at: 2, in: editor.page.focus)
            try await settle()
            #expect(isWritingLatex)
            if isBefore { press(.left, .left) } else { press(.right) }
            #expect(editor.equation == nil && editor.page.selection == (isBefore ? 2..<2 : 3..<3))
            try expectViewsToMatch()
        }
    }

    @Test func anEquationBlockShowsItsLatexWhileTheCaretIsInIt() async throws {
        defer { window.close() }
        type("One\n$$")
        #expect(outline == ["title One", "equation "])
        type("\\frac{a}{b}")
        #expect(outline.last == "equation \\frac{a}{b}")
        try await Task.sleep(for: .milliseconds(500))
        try expectViewsToMatch()
        let open = try frame(1).height
        press(.enter)
        type("Three")
        #expect(outline == ["title One", "equation \\frac{a}{b}", "body Three"])
        try await Task.sleep(for: .milliseconds(500))
        let closed = try frame(1).height
        #expect(open - closed > 40 && closed > 30)
        try expectViewsToMatch()
        press(.up)
        #expect(editor.page.index == 1 && editor.openSource == editor.page.focus)
        try await Task.sleep(for: .milliseconds(500))
        #expect(try frame(1).height == open)
        press(.up)
        #expect(editor.page.index == 0 && editor.openSource == nil)
    }

    /// The box closes as the caret leaves, which moves what's under it.
    @Test func clickingInAndOutOfAnEquationBlockSelectsNothing() async throws {
        defer { window.close() }
        type("One\n$$x+y\nThree words here")
        #expect(outline == ["title One", "equation x+y", "body Three words here"])
        try await getReadyToClick()
        let drawn = try frame(1)
        try await click(drawn.midX, drawn.midY)
        #expect(editor.page.index == 1 && editor.page.selection == 3..<3)
        try expectViewsToMatch()
        let last = try frame(2)
        try mouse(.leftMouseDown, last.minX + 60, last.midY)
        try await Task.sleep(for: .milliseconds(200))
        try mouse(.leftMouseUp, last.minX + 60, last.midY)
        try await Task.sleep(for: .milliseconds(500))
        #expect(editor.page.index == 2 && editor.page.selection.isEmpty && editor.openSource == nil)
        try expectViewsToMatch()
    }
}
