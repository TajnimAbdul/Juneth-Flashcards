import AppKit
import SwiftUI

/// The text of a block as it's typed. It fills the width of the page, and sets its text in from the sides itself,
/// so that a line moves over in one go.
struct BlockTextEditor: NSViewRepresentable {
    let block: Block
    let editor: PageEditor
    let look: TextLook
    var leading: CGFloat = 0
    var trailing: CGFloat = 0
    /// Whether whole blocks are selected, which is shown behind them. Read from the page here, it could come with old text.
    let isQuiet: Bool
    /// Shown in it while it's empty.
    var prompt: String?
    let label: String

    func makeNSView(context: Context) -> BlockHost {
        let view = BlockTextView(id: block.id, editor: editor, kind: block.kind)
        let host = BlockHost(view)
        updateNSView(host, context: context)
        return host
    }

    func updateNSView(_ host: BlockHost, context: Context) {
        host.text.setAccessibilityLabel(label)
        host.text.setAccessibilityPlaceholderValue(prompt)
        host.text.show(block.text, look)
        host.text.isQuiet = isQuiet
        host.setInsets(leading: leading, trailing: trailing)
    }

    static func dismantleNSView(_ host: BlockHost, coordinator: ()) { host.text.editor.unregister(host.text) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BlockHost, context: Context) -> CGSize? {
        BlockText.size(block.text, look, leading + trailing, proposal)
    }
}

/// Keeps the text view at its full height while the space around it is still growing.
final class BlockHost: NSView {
    let text: BlockTextView
    private var leading: CGFloat = 0
    private var trailing: CGFloat = 0

    init(_ text: BlockTextView) {
        self.text = text
        super.init(frame: .zero)
        wantsLayer = true
        text.wantsLayer = true
        addSubview(text)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        placeText()
    }

    func setInsets(leading: CGFloat, trailing: CGFloat) {
        let shift = self.leading - leading
        self.leading = leading
        self.trailing = trailing
        placeText()
        if shift != 0, window != nil, text.string.isEmpty { glide(from: shift) }
    }

    private func placeText() {
        let width = max(0, bounds.width - leading - trailing)
        let frame = CGRect(x: leading, y: 0, width: width, height: text.height(width: width))
        if text.frame != frame { text.frame = frame }
    }

    /// An empty line is only a caret, which slides over to its new place.
    private func glide(from shift: CGFloat) { text.layer?.glide(from: shift, duration: PageStyle.springDuration) }
}

private extension CALayer {
    /// Slides sideways to where the layer already is. A slide still under way carries on underneath, so quick
    /// ones run together.
    func glide(from shift: CGFloat, duration: Double) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let spring = CASpringAnimation(perceptualDuration: duration, bounce: 0)
        spring.keyPath = "position.x"
        spring.isAdditive = true
        spring.fromValue = shift
        spring.toValue = 0
        spring.duration = spring.settlingDuration
        // A name of its own, or it would take the place of the one before.
        add(spring, forKey: "glide \(UUID())")
    }
}

/// Types into itself, and leaves everything that reaches past its own block to the `PageEditor`. A block
/// without text, such as a separator or an image, has one too, never seen and always empty, to take the keys while it's
/// selected.
final class BlockTextView: NSTextView {
    static let unlimited = CGSize(width: 100_000, height: 100_000)

    let id: Block.ID
    let editor: PageEditor

    private let isWhole: Bool
    private var look: TextLook?
    /// True while the text or selection is being set from the page, which has no need to hear of it.
    private var isAdopting = false
    /// What a change under way is putting in. `nil` between changes.
    private var inserted: String?
    /// Runs while the page is kept scrolled to the caret, up to a time.
    private var followLink: CADisplayLink?
    private var following: CFTimeInterval = 0
    private var caretObservation: NSKeyValueObservation?
    /// Shows neither a caret nor selected text.
    var isQuiet = false {
        didSet { if isQuiet != oldValue { colorCaret() } }
    }
    /// True while the caret comes in from another block. It's wherever it was last here, not where it's coming from.
    private var isArriving = false

    init(id: Block.ID, editor: PageEditor, kind: Block.Kind) {
        self.id = id
        self.editor = editor
        isWhole = !kind.hasText
        let storage = NSTextContentStorage()
        let manager = NSTextLayoutManager()
        let container = NSTextContainer(size: Self.unlimited)
        container.lineFragmentPadding = 0
        container.widthTracksTextView = kind != .code
        manager.textContainer = container
        manager.delegate = PillLayout.shared
        storage.addTextLayoutManager(manager)
        contents = storage
        super.init(frame: .zero, textContainer: container)

        // Its text has styles of its own, but only those `RichText` knows.
        isRichText = true
        importsGraphics = false
        usesFontPanel = false
        allowsUndo = false
        drawsBackground = false
        isVerticallyResizable = false
        isHorizontallyResizable = false
        textContainerInset = .zero
        clipsToBounds = false
        if kind.isSource {
            isAutomaticQuoteSubstitutionEnabled = false
            isAutomaticDashSubstitutionEnabled = false
            isAutomaticTextReplacementEnabled = false
            isAutomaticSpellingCorrectionEnabled = false
            isContinuousSpellCheckingEnabled = false
            isGrammarCheckingEnabled = false
        }
    }

    /// A text view doesn't hold on to it.
    private let contents: NSTextContentStorage

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: VoiceOver

    /// There's nothing to type into a separator or an image.
    override func accessibilityRole() -> NSAccessibility.Role? { isWhole ? .group : super.accessibilityRole() }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        editor.actions(for: id).map { action in
            NSAccessibilityCustomAction(name: action.name) {
                action.run()
                return true
            }
        }
    }

    // MARK: Following the page

    var written: RichText { textStorage?.richText ?? RichText() }

    var selection: Range<Int> { Range(selectedRange()) ?? 0..<0 }

    func height(width: CGFloat) -> CGFloat {
        look.map { Typeset.text(written, $0, width: width).size.height } ?? 0
    }

    /// Sets the text as the page has it. An input method's unfinished text is left alone.
    func show(_ text: RichText, _ look: TextLook) {
        guard !hasMarkedText(), text != written || look != self.look else { return }
        let isRestyled = look != self.look
        self.look = look
        setText(text)
        if isRestyled {
            colorCaret()
            typingAttributes = look.attributes(isFirstResponder ? editor.page.typingStyles : [])
        }
    }

    private func colorCaret() {
        guard let look else { return }
        insertionPointColor = isWhole || isQuiet ? .clear : look.ink.nsColor
        // The system's selection colour suits the app's appearance, which a deck's colours can go against.
        selectedTextAttributes = [.backgroundColor: isQuiet ? .clear : look.ink.nsColor.withAlphaComponent(0.2)]
    }

    private func setText(_ text: RichText) {
        guard let look, let textStorage else { return }
        let styled = look.string(text)
        let selection = selectedRange()
        isAdopting = true
        defer { isAdopting = false }
        if textStorage.string == styled.string {
            // Leaves the letters themselves, and any spelling marks on them, where they are.
            textStorage.beginEditing()
            styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { attributes, range, _ in
                textStorage.setAttributes(attributes, range: range)
            }
            textStorage.endEditing()
        } else {
            textStorage.setAttributedString(styled)
            let end = styled.length
            setSelectedRange(NSRange(location: min(selection.location, end), length: 0))
        }
    }

    func correct(_ text: RichText) {
        if !hasMarkedText(), text != written { setText(text) }
    }

    func adopt(_ text: RichText, selection: Range<Int>, typing: InlineStyles?) {
        guard !hasMarkedText() else { return }
        if text != written { setText(text) }
        isAdopting = true
        defer { isAdopting = false }
        isArriving = !isFirstResponder
        defer { isArriving = false }
        if isArriving { window?.makeFirstResponder(self) }
        if selectedRange() != NSRange(selection) { setSelectedRange(NSRange(selection)) }
        if let look, typing != nil || text.isEmpty { typingAttributes = look.attributes(editor.page.typingStyles) }
        keepCaretInSight()
    }

    func dropSelection() {
        guard selectedRange().length > 0 else { return }
        isAdopting = true
        setSelectedRange(NSRange(location: 0, length: 0))
        isAdopting = false
    }

    private var isFirstResponder: Bool { window?.firstResponder === self }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            editor.register(self)
        } else {
            // The link would keep the view alive.
            followLink?.invalidate()
            followLink = nil
        }
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        if !isAdopting { editor.select(selection, in: self) }
        return true
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        if !isAdopting, inserted == nil, isFirstResponder { editor.select(selection, in: self) }
    }

    /// A click with Shift in another block selects up to it, so the caret has to stay where it is.
    override var acceptsFirstResponder: Bool {
        let event = NSApp.currentEvent
        let isShiftClick = event?.type == .leftMouseDown && event?.modifierFlags.contains(.shift) == true
        return super.acceptsFirstResponder && !(isShiftClick && (editor.page.focus != id || editor.page.selectedBlocks != nil))
    }

    /// Only returns once the button is up, as selecting text goes on until then.
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.shift), editor.extendBlocks(to: id) { return }
        editor.startTextDrag()
        dragged = nil
        // The text view gets the events itself until the button is up, and only knows about its own text.
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.followDrag(.leftMouseDragged) } }
        RunLoop.main.add(timer, forMode: .common)
        super.mouseDown(with: event)
        timer.invalidate()
        followDrag(.leftMouseUp)
        editor.endTextDrag()
        guard editor.page.selectedBlocks == nil else { return }
        editor.finishClick()
        guard event.clickCount == 1, selection.count <= 1 else { return }
        if let place = equation(at: convert(event.locationInWindow, from: nil)) { editor.openEquation(at: place, in: id) }
    }

    /// How far down the window the pointer was last dragged to.
    private var dragged: CGFloat?

    /// Goes on while the pointer rests, as the page may be scrolling under it.
    private func followDrag(_ type: NSEvent.EventType) {
        // Other events come in between, some from the text view itself.
        if let event = NSApp.currentEvent, event.type == type, event.window === window, let content = window?.contentView {
            dragged = content.frame.height - event.locationInWindow.y
        }
        if let dragged { editor.dragText(from: id, to: dragged) }
    }

    private func equation(at point: CGPoint) -> Int? {
        let nearest = characterIndexForInsertion(at: point)
        return [nearest - 1, nearest].first { written.equation(at: $0) != nil && frame(of: NSRange(location: $0, length: 1)).contains(point) }
    }

    // MARK: Caret

    /// The system's own caret is a view, which it moves along with the text.
    override func didAddSubview(_ view: NSView) {
        super.didAddSubview(view)
        guard let caret = view as? NSTextInsertionIndicator else { return }
        caretObservation = caret.observe(\.frame, options: [.old, .new]) { [weak self] caret, change in
            guard let old = change.oldValue, let new = change.newValue else { return }
            MainActor.assumeIsolated { self?.glide(caret, from: old, to: new) }
        }
    }

    /// Slides the caret along its line. On another line, or where the pointer has put it, it's there at once.
    private func glide(_ caret: NSView, from old: CGRect, to new: CGRect) {
        let isOnSameLine = old.height > 0 && abs(old.midY - new.midY) < 1
        guard isOnSameLine, old.minX != new.minX, !isArriving, isFirstResponder else { return }
        switch NSApp.currentEvent?.type {
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp: return
        default: caret.layer?.glide(from: old.minX - new.minX, duration: PageStyle.caretGlide)
        }
    }

    // MARK: Typing

    override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
        guard !isWhole, editor.page.selectedBlocks == nil, super.shouldChangeText(in: range, replacementString: replacementString) else { return false }
        inserted = replacementString ?? ""
        return true
    }

    override func didChangeText() {
        super.didChangeText()
        let inserted = inserted ?? ""
        self.inserted = nil
        if !hasMarkedText() {
            let text = written
            // The room around inline code belongs to its last letter, which may be a new one. After an equation, a new
            // letter still has what goes with one.
            if textStorage?.hasForeignText == true || text.runs.contains(where: { !$0.styles.isDisjoint(with: [.code, .equation]) }) { setText(text) }
        }
        editor.take(from: self, inserted: inserted)
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        // Dictation can put in several lines at once, each of which is a block.
        guard editor.page.focus == id, editor.page.selectedBlocks == nil, !isWhole, !text.contains("\n") else { return editor.type(text) }
        super.insertText(string, replacementRange: replacementRange)
    }

    /// Starts a new line inside the block.
    func breakLine() { super.insertText("\n", replacementRange: selectedRange()) }

    override func keyDown(with event: NSEvent) {
        // The system asks for the same thing with Shift as without.
        let isReturn = event.charactersIgnoringModifiers == "\r"
        if isReturn, event.modifierFlags.contains(.shift), !hasMarkedText(), editor.menu == nil {
            doCommand(by: #selector(insertLineBreak(_:)))
        } else {
            super.keyDown(with: event)
        }
    }

    override func doCommand(by selector: Selector) {
        guard !editor.handle(selector, in: self) else { return }
        let before = selectedRange()
        super.doCommand(by: selector)
        // There's no more of this block to select.
        if selectedRange() == before, let reach = PageEditor.reach(of: selector) { editor.extendBlocks(reach) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if isFirstResponder, event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command {
            switch event.charactersIgnoringModifiers {
            case "b": editor.toggle(.bold)
            case "i": editor.toggle(.italic)
            case "\r": editor.leaveBlock()
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// All of the block first, and then all of the page.
    override func selectAll(_ sender: Any?) {
        if editor.page.selectedBlocks != nil || selection.count == written.length { editor.selectAllBlocks() } else { super.selectAll(sender) }
    }

    override func delete(_ sender: Any?) {
        if editor.page.selectedBlocks != nil { editor.deleteBlocks() } else { super.delete(sender) }
    }

    // MARK: Undo

    /// The page keeps track of changes. Given an undo manager, a text view adds steps of its own to it.
    override var undoManager: UndoManager? { nil }

    @objc func undo(_ sender: Any?) { editor.undo() }
    @objc func redo(_ sender: Any?) { editor.redo() }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)): editor.undoManager.canUndo
        case #selector(redo(_:)): editor.undoManager.canRedo
        case #selector(paste(_:)): Pasted.isAvailable(on: editor.board)
        case #selector(copy(_:)), #selector(cut(_:)): editor.page.selectedBlocks != nil || (isWhole ? editor.page.block.kind.isMedia : super.validateUserInterfaceItem(item))
        default: super.validateUserInterfaceItem(item)
        }
    }

    // MARK: Pasteboard

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    override func paste(_ sender: Any?) { editor.paste() }

    override func writeSelection(to board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        // Other apps would only get a mark in place of an equation.
        type == .string && written.hasEquation ? board.setString(written[selection].copied, forType: .string) : super.writeSelection(to: board, type: type)
    }

    override func copy(_ sender: Any?) {
        if editor.page.selectedBlocks != nil { editor.copyBlocks() } else if isWhole { editor.copyBlock() } else { super.copy(sender) }
    }

    override func cut(_ sender: Any?) {
        if editor.page.selectedBlocks != nil {
            editor.copyBlocks()
            return editor.deleteBlocks()
        }
        guard isWhole else { return super.cut(sender) }
        editor.copyBlock()
        editor.remove(id)
    }

    // MARK: Places

    /// A stretch of text, from this view's top left.
    private func frame(of range: NSRange) -> CGRect {
        guard let manager = textLayoutManager, let content = manager.textContentManager,
              let start = content.location(manager.documentRange.location, offsetBy: range.location),
              let end = content.location(start, offsetBy: range.length),
              let place = NSTextRange(location: start, end: end) else { return .zero }
        manager.ensureLayout(for: manager.documentRange)
        var frame: CGRect?
        manager.enumerateTextSegments(in: place, type: .standard, options: .rangeNotRequired) { _, segment, _, _ in
            frame = segment
            return false
        }
        return frame ?? CGRect(x: 0, y: 0, width: 0, height: look?.style.lineHeight ?? 0)
    }

    private var caretFrame: CGRect { frame(of: NSRange(location: selectedRange().location, length: 0)) }

    /// Where a letter is, from the top left of the block.
    func frameInHost(of index: Int, length: Int = 0) -> CGRect {
        frame(of: NSRange(location: index, length: length)).offsetBy(dx: self.frame.minX, dy: self.frame.minY)
    }

    var isCaretInFirstLine: Bool { caretFrame.minY < 1 }
    var isCaretInLastLine: Bool { caretFrame.maxY > bounds.height - 1 }

    /// How far across the window the caret is.
    var caretColumn: CGFloat { convert(caretFrame.origin, to: nil).x }

    /// The place nearest a column of the window, in whichever line is nearest a distance from the block's top.
    func offset(y: CGFloat, column: CGFloat) -> Int {
        let half = (look?.style.lineHeight ?? 0) / 2
        let x = convert(CGPoint(x: column, y: 0), from: nil).x
        return characterIndexForInsertion(at: CGPoint(x: x, y: max(half, min(y, bounds.height - half))))
    }

    // MARK: Scrolling

    /// The one the page is in. Code has another of its own inside it.
    var pageScroll: NSScrollView? {
        var found: NSScrollView?
        var view = superview
        while let next = view {
            if let scroll = next as? NSScrollView { found = scroll }
            view = next.superview
        }
        return found
    }

    /// The original only scrolls a scroll view of the text's own. This one's belongs to the card.
    override func scrollRangeToVisible(_ range: NSRange) {
        // The caret stays where the selection began, which can be a long way back.
        guard editor.page.selectedBlocks == nil else { return }
        // A page that fits has nothing to scroll, even if the card is still growing to hold it.
        guard !editor.fits || !(textContainer?.widthTracksTextView ?? true) else { return }
        scrollToVisible(frame(of: range).insetBy(dx: -1, dy: editor.fits ? 0 : -Spacing.sm))
    }

    /// Typing scrolls to the caret before there's room for the new letter, so this does it again after.
    override func setFrameSize(_ size: NSSize) {
        let hasGrown = size.height > frame.height || size.width > frame.width
        super.setFrameSize(size)
        if hasGrown, isFirstResponder { keepCaretInSight() }
    }

    /// Scrolls along with the caret until everything around it has stopped moving.
    private func keepCaretInSight() {
        following = CACurrentMediaTime() + 2.5 * PageStyle.springDuration
        guard followLink == nil else { return }
        followLink = displayLink(target: self, selector: #selector(follow))
        followLink?.add(to: .main, forMode: .common)
    }

    @objc private func follow() {
        if isFirstResponder { scrollRangeToVisible(selectedRange()) }
        if !isFirstResponder || CACurrentMediaTime() > following {
            followLink?.invalidate()
            followLink = nil
        }
    }
}
