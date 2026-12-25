import AppKit
import SwiftUI

/// The open `/` menu.
struct SlashMenu: Equatable {
    /// Where the `/` is in the text.
    let start: Int
    /// Where the `/` is on screen, from the top left of its block.
    var anchor: CGRect
    var commands: [EditorCommand]
    var selected = 0
}

/// Edits one side of a card. Each block has a text view of its own, and this holds what they show between them.
///
/// Text views type into themselves, then hand over the result. Everything else a key does is worked out by
/// `Page`, and the text views follow it. A new block's text view only turns up with SwiftUI's next update, so
/// letters typed before then come here from the old one.
@Observable
final class PageEditor: Identifiable {
    let cardID: Card.ID
    let side: Card.Side

    private(set) var page: Page
    private(set) var menu: SlashMenu?
    /// The menu, once there's a line on screen to put it beside.
    var shownMenu: SlashMenu? { frames[page.focus] == nil ? nil : menu }
    /// Where each block is, in global coordinates.
    var frames: [Block.ID: CGRect] = [:]
    /// The part of the card the page shows through, in global coordinates.
    var viewport = CGRect.zero
    /// The menu, in global coordinates. A click there doesn't count as leaving the card.
    var menuFrame = CGRect.zero

    @ObservationIgnored var finish: () -> Void = {}
    /// Whether all of the page can be seen, once anything moving has settled.
    @ObservationIgnored var fits = true

    @ObservationIgnored let undoManager = UndoManager()
    @ObservationIgnored private var views: [Block.ID: Weak] = [:]
    @ObservationIgnored private var lastStep = Step.own
    /// The page just after a typed shortcut took effect, when Backspace takes it back.
    @ObservationIgnored private var expanded: Page?
    /// The line last made by a click. It goes again if the caret leaves it with nothing on it.
    @ObservationIgnored private var opened: Block.ID?
    /// How far across the window the caret keeps to as it moves up and down through blocks.
    @ObservationIgnored private var column: CGFloat?

    private struct Weak { weak var view: BlockTextView? }
    /// Typing and deleting go on as one step to undo. Everything else is a step each.
    private enum Step { case typing, deleting, own }

    init(_ card: Card, side: Card.Side) {
        cardID = card.id
        self.side = side
        page = Page(card[side])
        undoManager.groupsByEvent = false
    }

    // MARK: Text views

    func register(_ view: BlockTextView) {
        views[view.id] = Weak(view: view)
        guard view.id == page.focus else { return }
        settle()
        if let menu { self.menu?.anchor = view.frameInHost(of: menu.start) }
    }

    func unregister(_ view: BlockTextView) {
        if views[view.id]?.view === view { views[view.id] = nil }
    }

    /// Brings the focused text view, if it's there yet, into line with the page.
    private func settle() {
        guard let view = views[page.focus]?.view, view.window != nil else { return }
        view.adopt(page.block.text, selection: page.selection, typing: page.typing)
        for (id, other) in views where id != page.focus { other.view?.dropSelection() }
    }

    // MARK: Changes

    static var spring: Animation? {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : Tuning.shared.values.spring
    }

    private func change(_ step: Step = .own, _ edit: (inout Page) -> Void) {
        var new = page
        edit(&new)
        guard new != page else { return }
        if new.blocks != page.blocks { remember(as: step) }
        // Going on to another line by writing, as Return does, keeps the one it came from.
        if new.focus != opened { opened = nil }
        show(new)
    }

    private func show(_ new: Page) {
        expanded = nil
        column = nil
        withAnimation(Self.spring) { page = new }
        settle()
    }

    private func remember(as step: Step) {
        defer { lastStep = step }
        guard step == .own || step != lastStep else { return }
        registerUndo(to: page)
    }

    private func registerUndo(to old: Page) {
        // Grouped by hand, or a letter and the shortcut it completes would be undone together.
        let isOurs = !undoManager.isUndoing && !undoManager.isRedoing
        if isOurs { undoManager.beginUndoGrouping() }
        undoManager.registerUndo(withTarget: self) { editor in
            MainActor.assumeIsolated {
                editor.registerUndo(to: editor.page)
                editor.lastStep = .own
                editor.closeMenu()
                editor.show(old)
            }
        }
        if isOurs { undoManager.endUndoGrouping() }
    }

    func undo() { step(undoManager.undo) { undoManager.canUndo } }
    func redo() { step(undoManager.redo) { undoManager.canRedo } }

    /// A line that was made and then left blank is already gone, so the step that made it has nothing to undo.
    private func step(_ go: () -> Void, while canGo: () -> Bool) {
        let old = page.blocks
        while canGo(), page.blocks == old { go() }
    }

    /// Takes on what a text view has just typed or deleted.
    func take(from view: BlockTextView, inserted: String) {
        let text = view.written, selection = view.selection
        startStepIfNewWord(inserted)
        change(inserted.isEmpty ? .deleting : .typing) { $0.take(text, selection: selection, in: view.id) }
        if !view.hasMarkedText() { follow(inserted) }
    }

    /// Types a letter that came to the text view of another block, as the one it's for isn't there yet.
    func type(_ string: String) {
        guard !string.contains("\n") else { return insert(string) }
        startStepIfNewWord(string)
        change(.typing) { $0.insert(string) }
        follow(string)
    }

    private func startStepIfNewWord(_ inserted: String) {
        let caret = page.selection.lowerBound
        if caret > 0, !inserted.isEmpty, !inserted.allSatisfy(\.isWhitespace),
           page.block.text[caret - 1..<caret].isBlank { lastStep = .own }
    }

    /// Does what the text just typed calls for: a shortcut it completes, or the menu.
    private func follow(_ inserted: String) {
        var new = page
        if !inserted.isEmpty, new.expandShortcut() {
            remember(as: .own)
            show(new)
            expanded = new
        }
        if menu != nil { filterMenu() } else if inserted == "/" { openMenu() }
    }

    /// Puts in text that wasn't typed, such as from the pasteboard.
    func insert(_ string: String) {
        change { $0.insert(string.replacing("\r\n", with: "\n")) }
    }

    func toggle(_ style: InlineStyles) { change { $0.toggle(style) } }

    func leaveBlock() { change { $0.leaveBlock() } }

    // MARK: Caret

    func select(_ range: Range<Int>, in view: BlockTextView) {
        guard page.focus != view.id || page.selection != range else { return }
        page.select(range, in: view.id)
        lastStep = .own
        expanded = nil
        column = nil
        if let menu, range.lowerBound <= menu.start || !range.isEmpty { closeMenu() } else if menu != nil { filterMenu() }
    }

    /// Takes a click on the card outside its text, in global coordinates. At the top or bottom of the card, or
    /// beside the gap between two lines, it starts a new line. Anywhere else, the caret goes in the nearest one.
    func click(at point: CGPoint) {
        if let gap = gap(at: point) { return openLine(at: gap) }
        let nearest = page.blocks.min { distance(from: point, to: $0.id) < distance(from: point, to: $1.id) }
        if let nearest, nearest.kind == .separator { return select(below: nearest.id) }
        guard let nearest, let view = views[nearest.id]?.view, let frame = frames[nearest.id] else { return }
        moveCaret(to: view, at: view.offset(y: point.y - frame.minY, column: point.x))
    }

    private func openLine(at gap: Int) {
        // The caret is already on a blank line there.
        if page.focus == opened, page.block.isBlank, page.index == gap || page.index == gap - 1 { return }
        let below = page.blocks.indices.contains(gap) ? page.blocks[gap].id : nil
        makeLine { page in page.openLine(at: page.blocks.firstIndex { $0.id == below } ?? page.blocks.count) }
    }

    private func select(below separator: Block.ID) {
        makeLine { page in
            if let index = page.blocks.firstIndex(where: { $0.id == separator }) { page.select(below: index) }
        }
    }

    /// Moves the caret in a way that may need a new line for it.
    private func makeLine(_ edit: (inout Page) -> Void) {
        removeOpenedIfBlank()
        let count = page.blocks.count
        lastStep = .own
        change { edit(&$0) }
        if page.blocks.count > count { opened = page.focus }
    }

    private func removeOpenedIfBlank() {
        guard let opened else { return }
        self.opened = nil
        var new = page
        new.removeBlank(opened)
        if new != page { withAnimation(Self.spring) { page = new } }
    }

    /// Called once a click in a text view is over. Any sooner, and the text would move under the pointer.
    func finishClick() {
        if page.focus != opened { removeOpenedIfBlank() }
    }

    /// The page as it's to be saved.
    func finished() -> [Block] {
        removeOpenedIfBlank()
        return page.blocks
    }

    /// Shows the caret somewhere else on the page.
    private func move(to new: Page) {
        var new = new
        if let opened, new.focus != opened {
            new.removeBlank(opened)
            self.opened = nil
        }
        lastStep = .own
        show(new)
    }

    /// How far a gap reaches over the lines on either side of it, as some gaps are too small to hit.
    private static let gapReach: CGFloat = 6

    /// Where on the page a click starts a new line, if it does.
    private func gap(at point: CGPoint) -> Int? {
        let count = page.blocks.count
        // A long page can go on out of sight past either end of the card.
        if point.y < viewport.minY { return 0 }
        if point.y > viewport.maxY { return count }
        let edges = page.blocks.indices.compactMap(edges)
        guard edges.count == count, let last = edges.last else { return nil }
        if point.y > last.bottom { return count }
        guard point.x < viewport.minX || point.x > viewport.maxX else { return nil }
        let gaps = zip(edges, edges.dropFirst()).enumerated().map { (index: $0 + 1, top: $1.0.bottom, bottom: $1.1.top) }
        return gaps
            .filter { $0.top - Self.gapReach <= point.y && point.y <= $0.bottom + Self.gapReach }
            .min { abs($0.top + $0.bottom - 2 * point.y) < abs($1.top + $1.bottom - 2 * point.y) }?
            .index
    }

    /// The top and bottom of a block, with any box it's in.
    private func edges(_ index: Int) -> (top: CGFloat, bottom: CGFloat)? {
        let blocks = page.blocks, block = blocks[index], tuning = Tuning.shared.values
        guard let frame = frames[block.id] else { return nil }
        if block.kind == .code { return (frame.minY - tuning.codePadding, frame.maxY + tuning.codePadding) }
        guard block.decoration == .block else { return (frame.minY, frame.maxY) }
        let startsBox = index == 0 || blocks[index - 1].decoration != .block
        let endsBox = index + 1 == blocks.count || blocks[index + 1].decoration != .block
        return (frame.minY - (startsBox ? tuning.blockEnds : 0), frame.maxY + (endsBox ? tuning.blockEnds : 0))
    }

    private func distance(from point: CGPoint, to id: Block.ID) -> CGFloat {
        guard let frame = frames[id] else { return .infinity }
        return max(frame.minY - point.y, point.y - frame.maxY, 0)
    }

    private func moveCaret(to view: BlockTextView, isAtTop: Bool, column: CGFloat) {
        moveCaret(to: view, at: view.offset(y: isAtTop ? 0 : .infinity, column: column))
    }

    private func moveCaret(to view: BlockTextView, at offset: Int) {
        var new = page
        new.select(offset..<offset, in: view.id)
        move(to: new)
    }

    private func neighbour(_ step: Int) -> BlockTextView? {
        page.line(step, from: page.index).flatMap { views[page.blocks[$0].id]?.view }
    }

    private func moveToEdge(of index: Int?, isStart: Bool) {
        guard let index else { return }
        let block = page.blocks[index], offset = isStart ? 0 : block.text.length
        var new = page
        new.select(offset..<offset, in: block.id)
        move(to: new)
    }

    // MARK: Keys

    /// Does what a key asks for. Returns `false` to leave it to the text view.
    func handle(_ command: Selector, in view: BlockTextView) -> Bool {
        if menu != nil, handleInMenu(command) { return true }
        // Until the new block's own text view arrives, everything is for the page.
        let isStale = view.id != page.focus
        let block = page.block, selection = page.selection
        switch command {
        case #selector(NSResponder.insertNewline(_:)):
            change { $0.pressReturn() }
        case #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            if isStale { return true }
            view.breakLine()
        case #selector(NSResponder.insertTab(_:)):
            change { $0.pressTab(isBackwards: false) }
        case #selector(NSResponder.insertBacktab(_:)):
            change { $0.pressTab(isBackwards: true) }
        case #selector(NSResponder.deleteBackward(_:)),
             #selector(NSResponder.deleteWordBackward(_:)),
             #selector(NSResponder.deleteToBeginningOfLine(_:)):
            if expanded == page {
                undoManager.undo()
            } else if selection == 0..<0 {
                change { $0.pressBackspaceAtStart() }
            } else if isStale {
                change(.deleting) { $0.delete(selection.isEmpty ? selection.lowerBound - 1..<selection.lowerBound : selection) }
            } else {
                return false
            }
        case #selector(NSResponder.deleteForward(_:)) where selection.isEmpty && selection.lowerBound == block.text.length:
            change { $0.pressDeleteAtEnd() }
        case #selector(NSResponder.moveUp(_:)) where selection.isEmpty && !isStale && view.isCaretInFirstLine:
            let column = column ?? view.caretColumn
            if let above = neighbour(-1) { moveCaret(to: above, isAtTop: false, column: column) } else { return false }
            self.column = column
        case #selector(NSResponder.moveDown(_:)) where selection.isEmpty && !isStale && view.isCaretInLastLine:
            let column = column ?? view.caretColumn
            if let below = neighbour(1) {
                moveCaret(to: below, isAtTop: true, column: column)
            } else if page.index + 1 < page.blocks.count {
                // Only separators are left, with nowhere to write under them.
                select(below: page.blocks[page.index + 1].id)
            } else {
                return false
            }
            self.column = column
        case #selector(NSResponder.moveLeft(_:)) where selection == 0..<0 && page.line(-1, from: page.index) != nil:
            moveToEdge(of: page.line(-1, from: page.index), isStart: false)
        case #selector(NSResponder.moveRight(_:)) where selection.isEmpty:
            var new = page
            if new.leaveInlineCode() {
                show(new)
            } else if selection.lowerBound == block.text.length, let below = page.line(1, from: page.index) {
                moveToEdge(of: below, isStart: true)
            } else {
                return isStale
            }
        case #selector(NSResponder.moveToBeginningOfDocument(_:)):
            moveToEdge(of: page.line(1, from: -1), isStart: true)
        case #selector(NSResponder.moveToEndOfDocument(_:)):
            moveToEdge(of: page.line(-1, from: page.blocks.count), isStart: false)
        case #selector(NSResponder.cancelOperation(_:)):
            finish()
        default:
            return isStale
        }
        return true
    }

    // MARK: Menu

    private func openMenu() {
        let start = page.selection.lowerBound - 1
        guard page.block.kind != .code, start >= 0, start == 0 || page.block.text[start - 1..<start].isBlank,
              !page.block.text.styles(before: start + 1).contains(.code) else { return }
        // A new block's text view says where it is when it arrives.
        let anchor = views[page.focus]?.view?.frameInHost(of: start) ?? .zero
        withAnimation(nil) { menu = SlashMenu(start: start, anchor: anchor, commands: EditorCommand.allCases) }
    }

    /// Narrows the menu to what's typed after the `/`, and closes it when nothing is left.
    private func filterMenu() {
        guard let menu else { return }
        let caret = page.selection.lowerBound
        guard caret > menu.start, page.block.text.length > menu.start,
              page.block.text[menu.start..<menu.start + 1].string == "/" else { return closeMenu() }
        let commands = EditorCommand.matching(page.block.text[menu.start + 1..<caret].string)
        guard !commands.isEmpty else { return closeMenu() }
        guard commands != menu.commands else { return }
        self.menu?.commands = commands
        self.menu?.selected = 0
    }

    func closeMenu() {
        if menu != nil { menu = nil }
        menuFrame = .zero
    }

    func highlight(_ index: Int) {
        if menu?.selected != index { menu?.selected = index }
    }

    func choose(_ command: EditorCommand) {
        guard let menu else { return }
        closeMenu()
        change {
            $0.delete(menu.start..<$0.selection.upperBound)
            command.apply(to: &$0)
        }
    }

    private func handleInMenu(_ command: Selector) -> Bool {
        guard let menu else { return false }
        switch command {
        case #selector(NSResponder.moveUp(_:)):
            highlight((menu.selected + menu.commands.count - 1) % menu.commands.count)
        case #selector(NSResponder.moveDown(_:)):
            highlight((menu.selected + 1) % menu.commands.count)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            choose(menu.commands[menu.selected])
        case #selector(NSResponder.cancelOperation(_:)):
            closeMenu()
        default:
            return false
        }
        return true
    }
}
