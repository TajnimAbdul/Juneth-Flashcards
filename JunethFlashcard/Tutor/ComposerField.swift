import AppKit

/// The equation in the box whose LaTeX is being written, in the same panel as on a card.
@Observable
final class ChatEquation {
    struct Open: Identifiable, Equatable {
        /// Each time it's opened is another, as the last panel may still be fading out.
        let id = UUID()
        /// What's written in the panel. The box only follows while it can be drawn.
        var latex: String
        let isBlock: Bool
        /// Where the equation is, in global coordinates.
        var anchor = CGRect.zero
    }

    var open: Open?
    @ObservationIgnored weak var field: Composer.Field?

    func write(_ latex: String) { field?.write(latex) }
    func close(isBefore: Bool = false) { field?.closeEquation(isBefore: isBefore) }
}

extension Composer {
    /// Draws code and equations as they're written, with the same shortcuts as on a card. A code block is one paragraph, and an
    /// equation is one letter, which only keeps its place. `ChatDraft` says what's what.
    final class Field: NSTextView {
        weak var coordinator: Coordinator?
        weak var equations: ChatEquation?
        /// Tests have one of their own.
        var board = NSPasteboard.general

        private var look: ChatLook?
        /// A text view doesn't hold on to it.
        private let contents: NSTextContentStorage
        /// What the next letter is set in, if not as the one before it.
        private var typing: InlineStyles?
        /// What a shortcut has just made, and what was typed for it, which Backspace gives back.
        private var expanded: (range: NSRange, typed: String)?
        /// Where the open equation is, and what was there before it was opened: nothing for a new one.
        private var opened: (place: Int, before: NSAttributedString)?
        private var known: (width: CGFloat, height: CGFloat)?
        private let caretGlide = CaretGlide()
        /// Over the box while a question is being written out.
        private(set) var typedLetters: TypedLetters?
        /// True while the caret goes along with its letters.
        private var isFollowing = false

        init() {
            let storage = NSTextContentStorage(), manager = NSTextLayoutManager()
            let container = NSTextContainer(size: CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
            container.lineFragmentPadding = 0
            container.widthTracksTextView = true
            manager.textContainer = container
            manager.delegate = PillLayout.shared
            storage.addTextLayoutManager(manager)
            contents = storage
            super.init(frame: CGRect(x: 0, y: 0, width: 300, height: 24), textContainer: container)
            isRichText = true
            importsGraphics = false
            usesFontPanel = false
            // It would only know the letters, and not what they were drawn as.
            allowsUndo = false
            drawsBackground = false
            textContainerInset = CGSize(width: 0, height: Self.inset)
            minSize = .zero
            maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
            isVerticallyResizable = true
            isHorizontallyResizable = false
            autoresizingMask = .width
            // In code and maths, they get in the way.
            isAutomaticQuoteSubstitutionEnabled = false
            isAutomaticDashSubstitutionEnabled = false
            isAutomaticTextReplacementEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        private static let inset: CGFloat = 2

        // MARK: Undo

        private struct Snapshot {
            let text: NSAttributedString
            let selection: NSRange
        }

        /// Typing and deleting go on as one step, word by word. Everything else is a step each.
        private enum Step { case typing, deleting, own }

        private var undos: [Snapshot] = [], redos: [Snapshot] = []
        /// The last step, and where in the text it got to.
        private var last: (step: Step, edge: Int) = (.own, 0)
        /// False while something changes that belongs to a step that has been noted already.
        private var isNoting = true

        /// Given one, a text view adds steps of its own to it.
        override var undoManager: UndoManager? { nil }

        private var snapshot: Snapshot { Snapshot(text: NSAttributedString(attributedString: attributedString()), selection: selectedRange()) }

        private func note(_ step: Step) {
            undos.append(snapshot)
            redos = []
            last.step = step
        }

        /// Does several things that are undone together.
        private func asOneStep(_ change: () -> Void) {
            guard isNoting else { return change() }
            note(.own)
            isNoting = false
            change()
            isNoting = true
        }

        override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
            finishWritingOut()
            guard super.shouldChangeText(in: range, replacementString: replacementString) else { return false }
            // An input method's unfinished text is part of what it becomes.
            guard isNoting, !hasMarkedText(), let new = replacementString else { return true }
            let step: Step = new.isEmpty ? .deleting : new.count == 1 && range.length == 0 ? .typing : .own
            let isNewWord = step == .typing && !new.allSatisfy(\.isWhitespace) && range.location > 0 && RichText.isSpace(text.character(at: range.location - 1))
            let goesOn = step == last.step && step != .own && last.edge == (step == .deleting ? NSMaxRange(range) : range.location)
            if !goesOn || isNewWord { note(step) } else { redos = [] }
            last.edge = range.location + new.utf16.count
            return true
        }

        @objc func undo(_ sender: Any?) { goBack(\.undos, \.redos) }
        @objc func redo(_ sender: Any?) { goBack(\.redos, \.undos) }

        private func goBack(_ from: ReferenceWritableKeyPath<Field, [Snapshot]>, _ to: ReferenceWritableKeyPath<Field, [Snapshot]>) {
            closeEquation()
            let now = snapshot
            // One that changed nothing in the end, such as an equation that was left empty, isn't a step.
            while let step = self[keyPath: from].popLast() {
                guard ChatDraft(step.text) != ChatDraft(now.text) else { continue }
                self[keyPath: to].append(now)
                textStorage?.setAttributedString(step.text)
                changedWithoutAStep()
                setSelectedRange(step.selection)
                scrollRangeToVisible(step.selection)
                break
            }
            last.step = .own
        }

        override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
            switch item.action {
            case #selector(undo(_:)): !undos.isEmpty
            case #selector(redo(_:)): !redos.isEmpty
            default: super.validateUserInterfaceItem(item)
            }
        }

        // MARK: The draft

        /// Without a new equation that nothing has been written in yet.
        var markdown: String {
            guard let textStorage else { return "" }
            guard let opened, equations?.open?.latex.allSatisfy(\.isWhitespace) == true, opened.place < textStorage.length else { return ChatDraft(textStorage).markdown }
            let text = NSMutableAttributedString(attributedString: textStorage)
            text.deleteCharacters(in: NSRange(location: opened.place, length: 1))
            return ChatDraft(text).markdown
        }

        func load(_ markdown: String) {
            guard let look, let textStorage else { return }
            finishWritingOut()
            (opened, expanded, typing) = (nil, nil, nil)
            equations?.open = nil
            var draft = ChatDraft(reading: markdown)
            draft.endInLine()
            (undos, redos, last.step) = ([], [], .own)
            known = nil
            // It hasn't been typed, so the caret has no way to go.
            caretGlide.jump {
                textStorage.setAttributedString(draft.styled(look))
                setSelectedRange(NSRange(location: textStorage.length, length: 0))
            }
        }

        // MARK: Writing out a question

        /// Writes what's in the box once more, with letters that hop. It's all there from the start, so it can be sent at any time.
        func writeOut(_ question: TypedQuestion, colors: [NSColor]) {
            finishWritingOut()
            // VoiceOver would say where the caret is after each letter.
            guard let scroll = enclosingScrollView, let textStorage, textStorage.length > 0, !NSWorkspace.shared.isVoiceOverEnabled else { return }
            let letters = (0..<textStorage.length).map { place in
                let letter = textStorage.attributedSubstring(from: NSRange(location: place, length: 1))
                return TypedLetters.Letter(text: letter, color: letter.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor ?? insertionPointColor)
            }
            let view = TypedLetters(letters, times: TypedQuestion.times(of: string), colors: colors) { [weak self] place in
                guard let self, let typedLetters, let foot = foot(of: place) else { return nil }
                return typedLetters.convert(foot, from: self)
            } reach: { [weak self] count in
                guard let self else { return }
                isFollowing = true
                caretGlide.type { self.setSelectedRange(NSRange(location: count, length: 0)) }
                isFollowing = false
            } finish: { [weak self] in
                self?.finishWritingOut()
            }
            view.frame = scroll.bounds.insetBy(dx: -LetterHop.room, dy: -LetterHop.room)
            view.autoresizingMask = [.width, .height]
            scroll.addSubview(view)
            // Any change to the text or its look brings the colours back.
            textStorage.addAttribute(.foregroundColor, value: NSColor.clear, range: NSRange(location: 0, length: textStorage.length))
            caretGlide.jump { setSelectedRange(NSRange(location: 0, length: 0)) }
            typedLetters = view
        }

        /// Shows all of it at once, if it's still being written.
        private func finishWritingOut() {
            guard let view = typedLetters else { return }
            typedLetters = nil
            view.removeFromSuperview()
            restyle()
            caretGlide.jump { setSelectedRange(NSRange(location: text.length, length: 0)) }
        }

        /// Where a letter starts on the line that it stands on, in the field.
        private func foot(of place: Int) -> CGPoint? {
            guard let manager = textLayoutManager, let location = contents.location(contents.documentRange.location, offsetBy: place),
                  let fragment = manager.textLayoutFragment(for: location) else { return nil }
            let inside = contents.offset(from: fragment.rangeInElement.location, to: location)
            guard let line = fragment.textLineFragments.first(where: { NSLocationInRange(inside, $0.characterRange) }) else { return nil }
            let lift = textStorage?.attribute(.lift, at: place, effectiveRange: nil) as? CGFloat ?? 0
            return CGPoint(
                x: textContainerOrigin.x + fragment.layoutFragmentFrame.minX + line.typographicBounds.minX + line.locationForCharacter(at: inside).x,
                y: textContainerOrigin.y + fragment.layoutFragmentFrame.minY + line.typographicBounds.minY + line.glyphOrigin.y - lift
            )
        }

        override func keyDown(with event: NSEvent) {
            finishWritingOut()
            super.keyDown(with: event)
        }

        func show(_ look: ChatLook) {
            guard look != self.look else { return }
            self.look = look
            insertionPointColor = look.ink.nsColor
            selectedTextAttributes = [.backgroundColor: look.ink.nsColor.withAlphaComponent(0.2)]
            restyle()
        }

        /// Sets everything as what it is by now. The letters themselves stay as they are.
        private func restyle() {
            guard let look, let textStorage, !hasMarkedText() else { return }
            known = nil
            let styled = ChatDraft(textStorage).styled(look)
            if styled.string == textStorage.string, !styled.isEqual(to: textStorage) {
                textStorage.beginEditing()
                styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { attributes, range, _ in textStorage.setAttributes(attributes, range: range) }
                textStorage.endEditing()
            }
            setTyping()
        }

        /// How tall all of it is.
        func height(for width: CGFloat) -> CGFloat {
            if let known, known.width == width { return known.height }
            guard let textStorage else { return 0 }
            let storage = NSTextContentStorage(), manager = NSTextLayoutManager()
            let container = NSTextContainer(size: CGSize(width: width, height: 0))
            container.lineFragmentPadding = 0
            manager.delegate = PillLayout.shared
            manager.textContainer = container
            storage.addTextLayoutManager(manager)
            storage.textStorage?.setAttributedString(textStorage)
            var bottom: CGFloat = 0
            manager.enumerateTextLayoutFragments(from: nil, options: [.ensuresLayout, .ensuresExtraLineFragment]) {
                bottom = max(bottom, $0.layoutFragmentFrame.maxY)
                return true
            }
            let height = ceil(max(bottom, look?.body.lineHeight ?? 0)) + 2 * Self.inset
            known = (width, height)
            return height
        }

        // MARK: Where the caret is

        override func didAddSubview(_ view: NSView) {
            super.didAddSubview(view)
            caretGlide.follow(view, in: self)
        }

        private var text: NSString { string as NSString }
        private var caret: Int { selectedRange().location }

        /// Without the break at its end.
        private func paragraph(at place: Int) -> NSRange {
            ChatDraft.paragraphs(of: text).last { $0.location <= place } ?? NSRange(location: 0, length: text.length)
        }

        /// What the paragraph at a place is, or `nil` for a line.
        private func block(at place: Int) -> String? {
            let start = paragraph(at: place).location
            return textStorage.flatMap { start < $0.length ? $0.attribute(ChatDraft.block, at: start, effectiveRange: nil) as? String : nil }
        }

        var isInCode: Bool { block(at: caret) == ChatDraft.code }

        private func styles(before place: Int) -> InlineStyles {
            guard let textStorage else { return [] }
            let line = paragraph(at: place)
            return textStorage.attributedSubstring(from: line).richText.styles(before: place - line.location).intersection(.code)
        }

        private var typingStyles: InlineStyles { typing ?? styles(before: caret) }

        private func setTyping() {
            guard let look else { return }
            typingAttributes = isInCode ? ChatDraft.codeAttributes(look) : look.draft.attributes(typingStyles)
        }

        override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
            // The learner wants it somewhere else, as with Select All.
            if !isFollowing, ranges != selectedRanges { finishWritingOut() }
            super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
            (typing, expanded) = (nil, nil)
            setTyping()
        }

        // MARK: Changing it

        /// A step of its own.
        private func replace(_ range: NSRange, with new: NSAttributedString, caret: Int? = nil) {
            asOneStep {
                guard shouldChangeText(in: range, replacementString: new.string) else { return }
                textStorage?.replaceCharacters(in: range, with: new)
                didChangeText()
                setSelectedRange(NSRange(location: caret ?? range.location + new.length, length: 0))
            }
        }

        private func plain(_ string: String) -> NSAttributedString { NSAttributedString(string: string, attributes: look?.draft.attributes([]) ?? [:]) }

        private func styled(_ parts: ChatDraft.Part...) -> NSAttributedString {
            var draft = ChatDraft(reading: "")
            draft.parts = parts
            return look.map(draft.styled) ?? NSAttributedString()
        }

        override func didChangeText() {
            restyle()
            super.didChangeText()
            // There's always a line to go on in after a block.
            guard !hasMarkedText(), let end = ChatDraft.paragraphs(of: text).last, block(at: end.location) != nil else { return }
            let selection = selectedRange()
            textStorage?.append(plain("\n"))
            restyle()
            super.didChangeText()
            setSelectedRange(selection)
        }

        /// The text is as it was, but looks different, which isn't a step.
        private func changedWithoutAStep() {
            restyle()
            coordinator?.changed(self)
        }

        // MARK: Typing

        override func insertText(_ string: Any, replacementRange: NSRange) {
            finishWritingOut()
            let typed = (string as? NSAttributedString)?.string ?? string as? String ?? ""
            // Dictation can put in several lines at once, and a real break would end the block.
            if isInCode, typed.contains("\n") {
                super.insertText(typed.replacing("\n", with: ChatDraft.lineBreak), replacementRange: replacementRange)
            } else {
                super.insertText(string, replacementRange: replacementRange)
            }
            if typed.count == 1, !hasMarkedText() { expand(typed) }
        }

        /// Opens an equation without the pointer.
        override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
            var actions: [NSAccessibilityCustomAction] = []
            textStorage?.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
                guard let equation = value as? InlineEquation else { return }
                actions.append(NSAccessibilityCustomAction(name: "Edit equation, \(Latex.spoken(equation.latex))") { [weak self] in
                    self?.openEquation(at: range.location)
                    return true
                })
            }
            return actions
        }

        /// What VoiceOver and other tools write goes the same way as what's typed or pasted.
        override func setAccessibilitySelectedText(_ text: String?) {
            guard let text else { return }
            if text.count > 1 { insert(text) } else { insertText(text, replacementRange: selectedRange()) }
        }

        /// Does what the letter just typed completes.
        private func expand(_ typed: String) {
            guard typed == "`" || typed == "$", selectedRange().length == 0 else { return }
            let caret = caret, line = paragraph(at: caret), before = text.substring(with: NSRange(location: line.location, length: caret - line.location))
            if isInCode {
                // The fence at the end, for those who write one.
                if before.hasSuffix(ChatDraft.lineBreak + "```"), caret == NSMaxRange(line) {
                    replace(NSRange(location: caret - 4, length: 4), with: plain(""))
                    setSelectedRange(NSRange(location: caret - 3, length: 0))
                }
                return
            }
            let after = text.substring(with: NSRange(location: caret, length: NSMaxRange(line) - caret))
            if before == "```" { return makeCode(NSRange(location: line.location, length: 3)) }
            if before == "$$", after.allSatisfy(\.isWhitespace) {
                return asOneStep {
                    replace(line, with: plain(""))
                    newEquation(isBlock: true)
                }
            }
            expandInline(typed, line, before)
        }

        private func expandInline(_ typed: String, _ line: NSRange, _ before: String) {
            guard let textStorage else { return }
            let units = Array(before.utf16), end = units.count - 1
            func styles(_ start: Int) -> [InlineStyles] {
                textStorage.attributedSubstring(from: NSRange(location: line.location + start, length: units.count - start)).richText.runs.map(\.styles)
            }
            func inside(_ start: Int) -> String { String(decoding: units[start + 1..<end], as: UTF16.self) }
            if typed == "$" {
                guard let start = RichText.equation(closedAt: end, in: units), styles(start).allSatisfy({ $0.isDisjoint(with: [.code, .equation]) }) else { return }
                finish(start, .equation(inside(start)))
            } else if styles(end) == [.code] {
                // In inline code, a backtick closes it.
                replace(NSRange(location: line.location + end, length: 1), with: plain(""))
                type([])
            } else if let start = units[..<end].lastIndex(of: 0x60), start + 1 < end, !RichText.isSpace(units[start + 1]), !RichText.isSpace(units[end - 1]),
                      start == 0 || (units[start - 1] != 0x60 && !RichText.isWordUnit(units[start - 1])), styles(start).allSatisfy(\.isEmpty) {
                finish(start, .init(text: inside(start), styles: .code))
            }

            /// Puts it in the place of what was typed for it.
            func finish(_ start: Int, _ run: RichText.Run) {
                let range = NSRange(location: line.location + start, length: units.count - start), typed = text.substring(with: range)
                replace(range, with: styled(.line(RichText(runs: [run]))))
                type([])
                expanded = (NSRange(location: range.location, length: run.length), typed)
            }
        }

        private func type(_ styles: InlineStyles) {
            typing = styles
            setTyping()
        }

        func write(_ command: EditorCommand) {
            window?.makeFirstResponder(self)
            switch command {
            case .code: makeCode()
            case .equation: newEquation(isBlock: true)
            case .inlineEquation: newEquation(isBlock: false)
            case .inlineCode: type(typingStyles.contains(.code) ? [] : .code)
            default: break
            }
        }

        /// Turns the line with the caret into a code block.
        /// - Parameter mark: What was typed for it, which goes.
        private func makeCode(_ mark: NSRange? = nil) {
            guard !isInCode else { return }
            let line = paragraph(at: caret), before = caret - line.location - (mark?.length ?? 0)
            let kept = NSMutableAttributedString(attributedString: textStorage?.attributedSubstring(from: line) ?? NSAttributedString())
            if let mark { kept.deleteCharacters(in: NSRange(location: 0, length: mark.length)) }
            // With its break, or there'd be nothing to say that an empty one is code.
            let hasBreak = NSMaxRange(line) < text.length
            let code = styled(.code(kept.richText.copied), .line(RichText()))
            replace(NSRange(location: line.location, length: line.length + (hasBreak ? 1 : 0)), with: code, caret: line.location + max(0, min(before, code.length - 1)))
            Announcement.post("Code block")
        }

        // MARK: Keys

        /// ⌘Return sends, and only from here, as it means something else in code on a card.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard window?.firstResponder === self || equations?.open != nil, event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
                  event.keyCode == 36 || event.keyCode == 76 else { return super.performKeyEquivalent(with: event) }
            coordinator?.parent.send()
            return true
        }

        /// Does what a key means here. `false` leaves it to the text view.
        func handle(_ selector: Selector) -> Bool {
            let selection = selectedRange(), line = paragraph(at: selection.location)
            switch selector {
            case #selector(insertNewline(_:)), #selector(insertLineBreak(_:)), #selector(insertNewlineIgnoringFieldEditor(_:)):
                super.insertText(isInCode ? ChatDraft.lineBreak : "\n", replacementRange: selection)
            case #selector(insertTab(_:)) where isInCode:
                super.insertText("    ", replacementRange: selection)
            case #selector(moveRight(_:)) where selection.length == 0 && !isInCode && typingStyles.contains(.code)
                && (selection.location == NSMaxRange(line) || !styles(before: selection.location + 1).contains(.code)):
                // Out of the code first, and then on.
                type([])
            case #selector(deleteBackward(_:)):
                if let expanded {
                    replace(expanded.range, with: plain(expanded.typed))
                } else {
                    return selection.length == 0 && selection.location == line.location && deleteBackwardAtStart(of: line)
                }
            default: return false
            }
            return true
        }

        private func deleteBackwardAtStart(of line: NSRange) -> Bool {
            if isInCode, let textStorage {
                // Back to plain lines.
                let code = textStorage.attributedSubstring(from: line).string.replacing(ChatDraft.lineBreak, with: "\n")
                let hasBreak = NSMaxRange(line) < text.length
                replace(NSRange(location: line.location, length: line.length + (hasBreak ? 1 : 0)), with: plain(code + (hasBreak ? "\n" : "")), caret: line.location)
                return true
            }
            guard line.location > 0, let above = block(at: line.location - 1) else { return false }
            let last = paragraph(at: line.location - 1)
            if above == ChatDraft.equation {
                replace(NSRange(location: last.location, length: last.length + 1), with: plain(""))
            } else {
                // The last line stays, as there's always one after a block.
                if line.length == 0, NSMaxRange(line) < text.length { replace(NSRange(location: line.location, length: 1), with: plain("")) }
                setSelectedRange(NSRange(location: NSMaxRange(last), length: 0))
            }
            return true
        }

        // MARK: Equations

        private func equation(_ latex: String, isBlock: Bool) -> NSAttributedString { styled(isBlock ? .equation(latex) : .line(RichText(runs: [.equation(latex)]))) }

        /// Puts in an empty one, and opens the panel to write it. It's only a step once something is written.
        private func newEquation(isBlock: Bool) {
            guard !isInCode else { return NSSound.beep() }
            // The step is noted now, and what's written in the panel is part of it.
            asOneStep {
                if selectedRange().length > 0 { replace(selectedRange(), with: plain("")) }
                if isBlock {
                    // On a line of its own.
                    var line = paragraph(at: caret)
                    if line.location < caret {
                        replace(NSRange(location: caret, length: 0), with: plain("\n"))
                        line = paragraph(at: caret)
                    }
                    if line.length > 0 || block(at: caret) != nil { replace(NSRange(location: caret, length: 0), with: plain("\n"), caret: caret) }
                }
            }
            let place = caret
            textStorage?.insert(equation("", isBlock: isBlock), at: place)
            open(place, "", before: NSAttributedString(), isBlock: isBlock)
        }

        private func open(_ place: Int, _ latex: String, before: NSAttributedString, isBlock: Bool) {
            opened = (place, before)
            equations?.open = .init(latex: latex, isBlock: isBlock)
            changedWithoutAStep()
            aimEquation()
        }

        /// Opens one that's there, to change its LaTeX.
        private func openEquation(at place: Int) {
            closeEquation()
            guard let textStorage, let latex = (textStorage.attribute(.attachment, at: place, effectiveRange: nil) as? InlineEquation)?.latex else { return }
            open(place, latex, before: textStorage.attributedSubstring(from: NSRange(location: place, length: 1)), isBlock: block(at: place) == ChatDraft.equation)
        }

        /// Takes on what's been written in the panel. The box keeps the last LaTeX that could be drawn.
        func write(_ latex: String) {
            guard let opened, let open = equations?.open, open.latex != latex else { return }
            // The dollars at its end, for those who write them.
            let end = open.isBlock ? "$$" : "$"
            if latex.hasSuffix(end), !latex.hasSuffix("\\$") {
                write(String(latex.dropLast(end.count)))
                return closeEquation()
            }
            equations?.open?.latex = latex
            guard Latex.problem(in: latex) == nil else { return }
            textStorage?.replaceCharacters(in: NSRange(location: opened.place, length: 1), with: equation(latex, isBlock: open.isBlock))
            changedWithoutAStep()
            aimEquation()
        }

        /// Puts the caret back, after the equation or before it. One that was left empty goes away.
        func closeEquation(isBefore: Bool = false) {
            guard let opened, let open = equations?.open, let textStorage else { return }
            self.opened = nil
            equations?.open = nil
            let latex = open.latex.trimmingCharacters(in: .whitespacesAndNewlines), place = NSRange(location: opened.place, length: 1)
            // Back to how it was, and then all of the change at once, as one step.
            textStorage.replaceCharacters(in: place, with: opened.before)
            let old = NSRange(location: opened.place, length: opened.before.length)
            let isSame = old.length == 0 ? latex.isEmpty : (opened.before.attribute(.attachment, at: 0, effectiveRange: nil) as? InlineEquation)?.latex == latex
            if isSame {
                changedWithoutAStep()
            } else {
                // For a new one, it has been noted already.
                isNoting = old.length > 0
                replace(old, with: latex.isEmpty ? plain("") : equation(latex, isBlock: open.isBlock))
                isNoting = true
            }
            // From the panel, as from another block on a card.
            caretGlide.jump {
                window?.makeFirstResponder(self)
                setSelectedRange(NSRange(location: min(text.length, opened.place + (isBefore || latex.isEmpty ? 0 : 1)), length: 0))
            }
            if let problem = Latex.problem(in: latex) { Announcement.post("This equation can’t be drawn. \(problem)") }
        }

        /// Tells the panel where the equation is now.
        func aimEquation() {
            guard let opened, let content = window?.contentView, opened.place < text.length else { return }
            var frame = frame(of: opened.place)
            // One in the middle grows both ways, and the panel stays still under the middle of it.
            if equations?.open?.isBlock == true { (frame.origin.x, frame.size.width) = (bounds.midX - EquationPanel.reach, 2 * EquationPanel.reach) }
            frame = convert(frame, to: nil)
            // SwiftUI's global space starts at the top left of the window, AppKit's at the bottom left.
            let anchor = CGRect(x: frame.minX, y: content.frame.height - frame.maxY, width: frame.width, height: frame.height)
            if equations?.open?.anchor != anchor { equations?.open?.anchor = anchor }
        }

        override func layout() {
            super.layout()
            // Once SwiftUI is done with what it's doing, as this can be in the middle of an update.
            if opened != nil { Task { aimEquation() } }
        }

        /// Where a letter is drawn, in the field.
        private func frame(of place: Int) -> CGRect {
            guard let manager = textLayoutManager, let start = contents.location(contents.documentRange.location, offsetBy: place),
                  let end = contents.location(start, offsetBy: 1), let range = NSTextRange(location: start, end: end) else { return .zero }
            manager.ensureLayout(for: contents.documentRange)
            var frame = CGRect.zero
            manager.enumerateTextSegments(in: range, type: .standard, options: .rangeNotRequired) { _, segment, _, _ in
                frame = segment
                return false
            }
            return frame.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
        }

        /// Only returns once the button is up, as selecting text goes on until then.
        override func mouseDown(with event: NSEvent) {
            finishWritingOut()
            super.mouseDown(with: event)
            guard event.clickCount == 1, !event.modifierFlags.contains(.shift), selectedRange().length <= 1 else { return }
            let point = convert(event.locationInWindow, from: nil), nearest = characterIndexForInsertion(at: point)
            let hit = [nearest - 1, nearest].first { place in
                place >= 0 && place < text.length && textStorage?.attribute(.attachment, at: place, effectiveRange: nil) is InlineEquation && frame(of: place).contains(point)
            }
            if let hit { openEquation(at: hit) }
        }

        // MARK: The keyboard

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, let coordinator, coordinator.parent.isFocused else { return }
            // Or it wouldn't be noticed when the keyboard should go back before anything is written.
            coordinator.wasFocused = true
            window.makeFirstResponder(self)
        }

        // Once SwiftUI is done with what it's doing, as this can be in the middle of an update.
        override func becomeFirstResponder() -> Bool {
            Task { coordinator?.parent.isFocused = true }
            return super.becomeFirstResponder()
        }

        override func resignFirstResponder() -> Bool {
            // The panel of an equation is still part of the box, so the card's keys stay off.
            Task { if equations?.open == nil, window?.firstResponder !== self { coordinator?.parent.isFocused = false } }
            return super.resignFirstResponder()
        }

        // MARK: Pasteboard

        override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string, .fileURL, .png, .tiff] }
        override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

        /// As Markdown, or only the letters from inside a code block.
        override func writeSelection(to board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
            guard type == .string, let textStorage else { return super.writeSelection(to: board, type: type) }
            let range = selectedRange(), part = textStorage.attributedSubstring(from: range)
            let isInsideCode = block(at: range.location) == ChatDraft.code && NSMaxRange(range) <= NSMaxRange(paragraph(at: range.location))
            return board.setString(isInsideCode ? part.string.replacing(ChatDraft.lineBreak, with: "\n") : ChatDraft(part).markdown, forType: .string)
        }

        override func paste(_ sender: Any?) {
            finishWritingOut()
            if take(board) { return }
            // Without its styles, but with any code and equations in it.
            if let text = board.string(forType: .string) { insert(text.replacing("\r\n", with: "\n")) }
        }

        private func insert(_ markdown: String) {
            guard let look else { return }
            let range = selectedRange()
            if isInCode { return replace(range, with: NSAttributedString(string: markdown.replacing("\n", with: ChatDraft.lineBreak), attributes: ChatDraft.codeAttributes(look))) }
            var draft = ChatDraft(reading: markdown)
            func isLine(_ part: ChatDraft.Part?) -> Bool { if case .line? = part { true } else { false } }
            // A block has its line to itself.
            if !isLine(draft.parts.first), paragraph(at: range.location).location < range.location { draft.parts.insert(.line(RichText()), at: 0) }
            draft.endInLine()
            replace(range, with: draft.styled(look))
        }

        override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
            take(sender.draggingPasteboard) || super.performDragOperation(sender)
        }

        private func take(_ board: NSPasteboard) -> Bool {
            guard case .images(let images)? = Pasted(board) else { return false }
            coordinator?.parent.addImages(images)
            return true
        }
    }
}

private extension ChatDraft {
    /// So there's somewhere to go on after a block.
    mutating func endInLine() {
        if case .line? = parts.last { return }
        parts.append(.line(RichText()))
    }
}
