import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

struct ChatDraftTests {
    /// What's sent is what was typed, whatever the box draws in its place.
    @Test func itGoesBothWays() {
        for text in [
            "", "Why?", "a\nb\n\nc", "Is `heapq` $O(\\log n)$, for $5 and $6?", "```\nlet x = 1\n\n// $y$\n```\n", "One\n```\na\n```\nTwo\n$$\\frac{a}{b}$$\nThree",
            "``a`b``", "~~~\n```\n~~~\n", "# not a heading\n- 2 * 3"
        ] { #expect(ChatDraft(reading: text).markdown == text, "\(text)") }
        #expect(ChatDraft(reading: "```swift\nlet x\n```\nb").parts == [.code("let x"), .line(RichText("b"))])
        #expect(ChatDraft(reading: "$$\nx\n= 1\n$$").parts == [.equation("x = 1")])
        // It's drawn as one, and read back from that.
        let look = ChatLook(.light), draft = ChatDraft(reading: "a `b` $c$\n```\nd\ne\n```\n$$f$$\n")
        #expect(ChatDraft(draft.styled(look)) == draft)
        #expect(ChatDraft.paragraphs(of: "a\n\nb" as NSString) == [NSRange(location: 0, length: 1), NSRange(location: 2, length: 0), NSRange(location: 3, length: 1)])
    }
}

/// Writes in the tutor's box with real clicks and keys. With the typing tests, which run one at a time.
extension TypingTests {
    private struct Box {
        let screen: StudyScreen
        let kit: TutorKit
        let field: Composer.Field

        var draft: String { kit.tutor.conversation.draft }
        /// What's drawn, with a mark for each equation.
        var shown: String { field.string.replacing("\u{2028}", with: "|") }
        var isWritingLatex: Bool { (screen.window.firstResponder as? NSTextView)?.delegate is NSTextField }

        func type(_ text: String) async throws {
            for letter in text { try await screen.press(letter == "\n" ? "\r" : String(letter), code: letter == "\n" ? 36 : letter == " " ? 49 : 0) }
        }

        func backspace() async throws { try await screen.press("\u{7F}", code: 51) }
        func undo() { NSApp.sendAction(Selector(("undo:")), to: screen.window.firstResponder, from: nil) }

        /// In the middle of a letter.
        func click(on place: Int) async throws {
            let frame = field.firstRect(forCharacterRange: NSRange(location: place, length: 1), actualRange: nil)
            let point = screen.window.convertFromScreen(frame)
            try await screen.click(at: CGPoint(x: point.midX, y: screen.window.contentView!.frame.height - point.midY))
        }
    }

    private func box(_ replies: FakeGemini.Reply...) async throws -> Box {
        let store = LibraryStore(fileURL: nil), deck = store.createDeck("Graphs"), server = FakeGemini()
        _ = store.addCards([CardText(front: [Block(.title, "How long does BFS take?")], back: [Block(.title, "O(n + m)")])], toDeck: deck.id)
        replies.forEach(server.add)
        let kit = try TutorKit(server, store: store)
        let screen = try await StudyScreen(store: store, deck: deck.id, tutor: kit.tutor)
        try await screen.press("j", code: 38, .command)
        #expect(await screen.becomes { screen.window.firstResponder is Composer.Field })
        try await screen.settle(500)
        return Box(screen: screen, kit: kit, field: try #require(screen.window.firstResponder as? Composer.Field))
    }

    @Test func codeInALineIsDrawnAsItsClosed() async throws {
        defer { window.close() }
        let box = try await box()
        defer { box.screen.window.close() }
        try await box.type("a `b c`")
        #expect(box.shown == "a b c" && box.draft == "a `b c`")
        // What's typed next isn't code.
        try await box.type(" d")
        #expect(box.draft == "a `b c` d")
        for _ in 0..<2 { try await box.backspace() }
        // Typed again after it, a letter goes on with the code, and a backtick or the right arrow ends it.
        try await box.type("x`y")
        #expect(box.draft == "a `b cx`y")
        // Backspace gives back what was typed, right after.
        try await box.type(" `z`")
        try await box.backspace()
        #expect(box.shown == "a b cxy `z`")
        box.undo()
        #expect(box.shown == "a b cxy z")
    }

    @Test func aFenceMakesACodeBlock() async throws {
        defer { window.close() }
        let box = try await box(.says("Yes."))
        defer { box.screen.window.close() }
        try await box.type("Hi\n```")
        #expect(box.shown == "Hi\n\n" && box.field.isInCode)
        let low = box.field.frame.height
        // Return stays in it, Tab indents, and nothing in it is a shortcut or opens the menu.
        try await box.type("for x:\n")
        try await box.screen.press("\t", code: 48)
        try await box.type("`y` $z$ /")
        #expect(box.shown == "Hi\nfor x:|    `y` $z$ /\n" && box.screen.find("Commands") == nil)
        #expect(await box.screen.becomes { box.field.frame.height > low + 15 })
        // The closing fence goes on after it, for those who type one.
        try await box.type("\n```So?")
        #expect(box.shown == "Hi\nfor x:|    `y` $z$ /\nSo?" && box.draft == "Hi\n```\nfor x:\n    `y` $z$ /\n```\nSo?")
        try await box.screen.press("\r", code: 36, .command)
        #expect(await box.screen.becomes { box.kit.answers == ["Yes."] })
        #expect(box.kit.tutor.conversation.chat.messages.first?.text == "Hi\n```\nfor x:\n    `y` $z$ /\n```\nSo?")
        #expect(box.shown.isEmpty && box.draft.isEmpty)
    }

    @Test func backspaceTakesACodeBlockAway() async throws {
        defer { window.close() }
        let box = try await box()
        defer { box.screen.window.close() }
        try await box.type("```a\nb")
        #expect(box.shown == "a|b\n")
        // There's always a line after it, from where Backspace goes back in.
        try await box.screen.press("\u{F701}", code: 125)
        #expect(!box.field.isInCode)
        try await box.backspace()
        #expect(box.field.isInCode && box.shown == "a|b\n")
        box.field.setSelectedRange(NSRange(location: 0, length: 0))
        try await box.backspace()
        #expect(box.shown == "a\nb\n" && !box.field.isInCode && box.draft == "a\nb\n")
        box.undo()
        #expect(box.shown == "a|b\n")
    }

    @Test func dollarsDrawAnEquationThatOpensWithAClick() async throws {
        defer { window.close() }
        let box = try await box()
        defer { box.screen.window.close() }
        try await box.type("Is $5 \\geq 4$ so?")
        #expect(box.shown == "Is \u{FFFC} so?" && box.draft == "Is $5 \\geq 4$ so?")
        try await box.click(on: 3)
        #expect(await box.screen.becomes { box.isWritingLatex && box.screen.find("LaTeX of the equation") != nil })
        // The box keeps what can be drawn while the rest is typed. Space and J aren't the card's keys here either.
        try await box.type("^{2 j")
        #expect(box.draft == "Is $5 \\geq 4^$ so?" || box.draft == "Is $5 \\geq 4$ so?")
        try await box.type("}")
        #expect(box.draft == "Is $5 \\geq 4^{2 j}$ so?" && !box.screen.session.isFlipped)
        // Escape closes only the panel.
        try await box.screen.press("\u{1B}", code: 53)
        #expect(await box.screen.becomes { box.screen.find("LaTeX of the equation") == nil && box.screen.window.firstResponder === box.field })
        #expect(box.field.selectedRange() == NSRange(location: 4, length: 0) && box.screen.find("Message to the tutor") != nil)
        // All of it is one step.
        box.undo()
        #expect(box.draft == "Is $5 \\geq 4$ so?")
    }

    @Test func twoDollarsAddAnEquationBlock() async throws {
        defer { window.close() }
        let box = try await box(.says("Yes."))
        defer { box.screen.window.close() }
        try await box.type("Hi\n$$")
        #expect(await box.screen.becomes { box.isWritingLatex })
        #expect(box.draft == "Hi\n" || box.draft == "Hi\n\n")
        try await box.type("\\frac{a}{b}")
        try await box.screen.settle(400)
        let panel = try #require(box.screen.find("LaTeX of the equation")).frame, field = box.screen.window.convertToScreen(box.field.convert(box.field.bounds, to: nil))
        #expect(abs(panel.midX - field.midX) < 30)
        _ = try Snapshot.draw(box.screen.window, name: "box-equation")
        try await box.type("$$")
        #expect(await box.screen.becomes { box.screen.window.firstResponder === box.field })
        #expect(box.shown == "Hi\n\u{FFFC}\n" && box.draft == "Hi\n$$\\frac{a}{b}$$\n")
        // A click opens it again, and ⌘Return sends from there too.
        try await box.click(on: 3)
        #expect(await box.screen.becomes { box.isWritingLatex })
        try await box.type("+1")
        try await box.screen.press("\r", code: 36, .command)
        #expect(await box.screen.becomes { box.kit.answers == ["Yes."] })
        #expect(box.kit.tutor.conversation.chat.messages.first?.text == "Hi\n$$\\frac{a}{b}+1$$")
        #expect(box.shown.isEmpty)
    }

    @Test func theMenuAddsThemToo() async throws {
        defer { window.close() }
        let box = try await box()
        defer { box.screen.window.close() }
        // One that's left empty goes away.
        try await box.type("So /inline eq\n")
        #expect(await box.screen.becomes { box.isWritingLatex })
        try await box.backspace()
        #expect(await box.screen.becomes { box.screen.window.firstResponder === box.field })
        #expect(box.shown == "So " && box.draft == "So ")
        try await box.type("/equation\n")
        #expect(await box.screen.becomes { box.isWritingLatex })
        try await box.type("x\n")
        #expect(await box.screen.becomes { box.draft == "So \n$$x$$\n" })
        try await box.screen.press("\u{F701}", code: 125)
        try await box.type("/code\nlet x")
        #expect(box.draft == "So \n$$x$$\n```\nlet x\n```\n")
        try await box.screen.press("\u{F701}", code: 125)
        try await box.type("/inline c\na` b")
        #expect(box.draft == "So \n$$x$$\n```\nlet x\n```\n`a` b")
    }

    @Test func pastedMarkdownIsDrawn() async throws {
        defer { window.close() }
        let box = try await box(), board = NSPasteboard(name: .init(UUID().uuidString))
        defer {
            board.releaseGlobally()
            box.screen.window.close()
        }
        box.field.board = board
        board.clearContents()
        board.setString("See `a` and $b$\n```swift\nlet c\n```", forType: .string)
        try await box.type("1 ")
        box.field.paste(nil)
        #expect(box.shown == "1 See a and \u{FFFC}\nlet c\n" && box.draft == "1 See `a` and $b$\n```\nlet c\n```\n")
        // It's copied as Markdown again, but code from inside a block as it is.
        box.field.selectAll(nil)
        #expect(box.field.writeSelection(to: board, type: .string) && board.string(forType: .string) == box.draft)
        box.field.setSelectedRange((box.field.string as NSString).range(of: "let"))
        #expect(box.field.writeSelection(to: board, type: .string) && board.string(forType: .string) == "let")
    }

    @Test func escapeClosesTheMenuBeforeTheChat() async throws {
        defer { window.close() }
        let box = try await box()
        defer { box.screen.window.close() }
        try await box.type("/")
        #expect(await box.screen.becomes { box.screen.find("Commands") != nil })
        try await box.screen.press("\u{1B}", code: 53)
        #expect(await box.screen.becomes { box.screen.find("Commands") == nil })
        #expect(box.screen.find("Message to the tutor") != nil && box.draft == "/" && box.screen.window.firstResponder === box.field)
        try await box.screen.press("\u{1B}", code: 53)
        #expect(await box.screen.becomes { box.screen.find("Message to the tutor") == nil })
    }

    /// Drawn with what the user's screenshots had in them.
    @Test(arguments: [ColorScheme.light, .dark]) func howTheBoxLooks(scheme: ColorScheme) async throws {
        defer { window.close() }
        let look = ChatLook(scheme), field = Composer.Field()
        field.show(look)
        field.load("Hello this is a test\n```\nthis is a code block\n    with two lines\n```\nthis is `inline code` and this is $5 \\geq 4$ math equation, over $\\frac{a}{b}$ more than one line?\n$$\\sum_{i=1}^n i = \\frac{n(n+1)}{2}$$\nDone")
        let height = field.height(for: 460)
        #expect(height > 200 && height < 340, "\(height)")
        let drawn = try await Snapshot.draw(Held(view: field).frame(width: 460, height: height).padding(20).background(look.sheet.color()), CGSize(width: 500, height: height + 40), scheme, name: "box")
        #expect(drawn.colors > 4)
        #expect(abs(field.frame.height - height) < 2, "\(field.frame.height) \(height)")
    }

    private struct Held: NSViewRepresentable {
        let view: NSView
        func makeNSView(context: Context) -> NSView { view }
        func updateNSView(_ view: NSView, context: Context) {}
    }
}

extension TypingTests {
    @Test func theBoxIsUndoneWordByWord() async throws {
        defer { window.close() }
        let box = try await box()
        defer { box.screen.window.close() }
        try await box.type("one two `x`")
        for shown in ["one two `x`", "one two ", "one ", ""] {
            box.undo()
            #expect(box.shown == shown)
        }
        for shown in ["one ", "one two "] {
            NSApp.sendAction(Selector(("redo:")), to: box.screen.window.firstResponder, from: nil)
            #expect(box.shown == shown && box.draft == shown)
        }
        try await box.type("$$")
        #expect(!box.shown.contains("\u{FFFC}"))
        // An equation that's left empty isn't a step.
        try await box.type("\n$$")
        #expect(await box.screen.becomes { box.isWritingLatex })
        try await box.backspace()
        #expect(await box.screen.becomes { box.screen.window.firstResponder === box.field })
        box.undo()
        #expect(box.shown == "one two $$\n$$")
    }
}

extension TypingTests {
    /// The home screen has a chat too, where the arrow keys would otherwise turn the cards.
    @Test func theBoxTakesTheKeysOnTheHomeScreen() async throws {
        final class KeyWindow: NSPanel {
            override var isKeyWindow: Bool { true }
            override var canBecomeKey: Bool { false }
        }
        defer { window.close() }
        FontLibrary.registerBundledFonts()
        let kit = try TutorKit(FakeGemini()), home = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 1300, height: 900), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        home.isReleasedWhenClosed = false
        home.contentView = NSHostingView(rootView: HomeView(studyToday: { _ in }, study: { _, _ in }, openSettings: {}).environment(kit.store).environment(\.tutor, kit.tutor))
        home.orderBack(nil)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: home)
        defer { home.close() }
        func press(_ character: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) async throws {
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: home.windowNumber,
                context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code
            ))
            if !modifiers.contains(.command) || !home.performKeyEquivalent(with: event) { home.sendEvent(event) }
            try await Task.sleep(for: .milliseconds(150))
        }
        try await Task.sleep(for: .milliseconds(400))
        try await press("j", 38, .command)
        try await Task.sleep(for: .milliseconds(700))
        #expect(home.firstResponder is Composer.Field)
        let field = try #require(home.firstResponder as? Composer.Field)
        for isClicked in [false, true] {
            if isClicked {
                let frame = field.convert(field.bounds, to: nil)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    NSApp.postEvent(try #require(NSEvent.mouseEvent(
                        with: type, location: CGPoint(x: frame.midX, y: frame.midY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: home.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
                    )), atStart: false)
                    try await Task.sleep(for: .milliseconds(60))
                }
                try await Task.sleep(for: .milliseconds(300))
            }
            try await press("\u{F703}", 124)
            try await press("a", 0)
            #expect(home.firstResponder === field && kit.tutor.conversation.draft == (isClicked ? "aa" : "a"), "\(isClicked)")
        }
        try await press(" ", 49)
        try await press("/", 44)
        #expect(home.control("Commands") != nil)
        try await press("\u{1B}", 53)
        #expect(home.control("Message to the tutor") != nil && home.control("Commands") == nil)
        try await press("\u{1B}", 53)
        for _ in 0..<30 where home.control("Message to the tutor") != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(home.control("Message to the tutor") == nil)
    }
}

extension TypingTests {
    /// As on a card: the letter is there at once, and the caret slides after it, but only along its line.
    @Test func theBoxsCaretGlidesAlongItsLine() async throws {
        defer { window.close() }
        let box = try await box()
        defer { box.screen.window.close() }
        func caret() throws -> (layer: CALayer, frame: CGRect, glides: Int) {
            let caret = try #require(box.field.subviews.first { $0 is NSTextInsertionIndicator }), layer = try #require(caret.layer)
            return (layer, caret.frame, (layer.animationKeys() ?? []).count { layer.animation(forKey: $0) is CASpringAnimation })
        }
        /// Without the wait of `box.type`, in which the caret would get there.
        func key(_ letter: String, _ code: UInt16 = 0) throws {
            box.screen.window.sendEvent(try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: box.screen.window.windowNumber, context: nil,
                characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: code
            )))
        }
        try await box.type("One")
        try await Task.sleep(for: .seconds(1))
        // A caret that a click has moved doesn't glide, and the app's last event may be one from another test.
        while [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(NSApp.currentEvent?.type) {
            NSApp.postEvent(try #require(NSEvent.otherEvent(
                with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0
            )), atStart: false)
            try await Task.sleep(for: .milliseconds(20))
        }
        let before = try caret()
        #expect(before.glides == 0)
        try key("m")
        let after = try caret()
        #expect(box.shown == "Onem" && after.glides == 1 && after.frame.minX > before.frame.minX)
        try await Task.sleep(for: .milliseconds(30))
        let midway = try #require(after.layer.presentation()).frame.minX
        #expect(before.frame.minX < midway && midway < after.frame.minX)
        // Quick letters run together, and a new line has nothing left of that.
        try key("m")
        #expect(try caret().glides == 2)
        try key("\r", 36)
        #expect(try caret().glides == 0)
        #expect(try caret().frame.minY > after.frame.minY)
        // Back along the line, over code that's drawn as it's closed.
        try await box.type("a `b`")
        try await box.screen.settle(600)
        try key("\u{F702}", 123)
        #expect(try caret().glides == 1)
        // What the app puts there hasn't been typed.
        try await box.screen.settle(600)
        box.kit.tutor.conversation.draft = "Give me a hint"
        #expect(await box.screen.becomes { box.shown == "Give me a hint" })
        #expect(try caret().glides == 0)
        try await box.screen.settle(300)
        #expect(try caret().glides == 0)
    }

    // MARK: A question that's written out

    /// The colour that the field itself draws a letter in.
    private func isSeen(_ place: Int, in field: Composer.Field) -> Bool {
        (field.textStorage?.attribute(.foregroundColor, at: place, effectiveRange: nil) as? NSColor)?.alphaComponent ?? 0 > 0
    }

    @Test func aQuestionIsWrittenOutWithHoppingLetters() async throws {
        defer { window.close() }
        let box = try await box(), question = "Give me a hint", length = question.count
        defer { box.screen.window.close() }
        box.kit.tutor.conversation.suggest(question)
        #expect(await box.screen.becomes { box.field.typedLetters != nil })
        // All of it is there at once, but it's drawn letter by letter, with the caret after the last one.
        #expect(box.draft == question && box.shown == question && !isSeen(0, in: box.field) && box.field.selectedRange().location < length)
        var carets: [Int] = []
        for shot in 0..<200 where box.field.typedLetters != nil {
            carets.append(box.field.selectedRange().location)
            if [4, 8, 12, 16].contains(shot) { _ = try Snapshot.draw(box.screen.window, name: "typed-\(shot)") }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(carets == carets.sorted() && Set(carets).count > 6 && carets.last == length, "\(carets)")
        #expect((0..<length).allSatisfy { isSeen($0, in: box.field) } && box.field.selectedRange() == NSRange(location: length, length: 0))
        _ = try Snapshot.draw(box.screen.window, name: "typed-done")
        // The same card again.
        box.kit.tutor.conversation.suggest(question)
        #expect(await box.screen.becomes { box.field.typedLetters != nil })
        // What's typed meanwhile goes after it, and it's all shown.
        try await box.type("s")
        #expect(box.field.typedLetters == nil && box.draft == question + "s" && (0...length).allSatisfy { isSeen($0, in: box.field) })
        // That's the learner's own now, so the next card leaves it.
        box.kit.tutor.conversation.suggest(question)
        try await box.screen.settle(200)
        #expect(box.field.typedLetters == nil && box.draft == question + "s")
    }

    @Test func aQuestionCanBeSentWhileItsWrittenOut() async throws {
        defer { window.close() }
        let box = try await box(.says("Think of the edges."))
        defer { box.screen.window.close() }
        box.kit.tutor.conversation.suggest("Give me a hint")
        #expect(await box.screen.becomes { box.field.typedLetters != nil })
        try await box.screen.press("\r", code: 36, .command)
        #expect(await box.screen.becomes { box.kit.answers == ["Think of the edges."] })
        #expect(box.kit.tutor.conversation.chat.messages.first?.text == "Give me a hint" && box.field.typedLetters == nil && box.draft.isEmpty)
    }

    @Test func selectingAllOfItShowsIt() async throws {
        defer { window.close() }
        let box = try await box()
        defer { box.screen.window.close() }
        box.kit.tutor.conversation.suggest("Explain this card")
        #expect(await box.screen.becomes { box.field.typedLetters != nil })
        box.field.selectAll(nil)
        #expect(box.field.typedLetters == nil && box.field.selectedRange() == NSRange(location: 0, length: 17) && isSeen(3, in: box.field))
    }
}
