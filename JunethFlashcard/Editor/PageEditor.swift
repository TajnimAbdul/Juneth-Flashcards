import AppKit
import SwiftUI

/// The open `/` menu.
struct SlashMenu: Equatable, Identifiable {
    /// Each time it's opened is another, as the last one may still be fading out.
    let id = UUID()
    /// Where the `/` is in the text.
    let start: Int
    /// Where the `/` is on screen, from the top left of its block.
    var anchor: CGRect
    /// What's typed to narrow it for the selected blocks, where there's no text to type it in. `nil` in a line.
    var query: String?
    var commands: [EditorCommand]
    var selected = 0
}

/// The equation inside a line whose LaTeX is being written, in a panel beside it.
struct OpenEquation: Equatable, Identifiable {
    /// Each time it's opened is another, as the last panel may still be fading out.
    let id = UUID()
    let block: Block.ID
    /// Where it is in the text.
    let place: Int
    /// What's written in the panel. The page only follows while it can be drawn.
    var latex: String
    /// Where it is on screen, from the top left of its block.
    var anchor: CGRect
    /// The page to go back to when it's undone. `nil` for a new equation, as adding it is a step already.
    let before: Page?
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
    private(set) var equation: OpenEquation?
    /// The equation block whose LaTeX shows. That's the one with the caret, but it only closes once a click elsewhere is
    /// over, as the text would move under the pointer.
    private(set) var openSource: Block.ID?
    /// Where each block is, in global coordinates.
    var frames: [Block.ID: CGRect] = [:]
    /// The part of the card the page shows through, in global coordinates.
    var viewport = CGRect.zero
    /// Where the page starts, in global coordinates. Out of sight once it's scrolled.
    var top: CGFloat = 0
    /// The block the pointer is level with.
    private(set) var hovered: Block.ID?
    private(set) var drag: BlockDrag?
    /// The menu, in global coordinates. A click there doesn't count as leaving the card.
    var menuFrame = CGRect.zero
    /// The panel with an equation's LaTeX, in global coordinates. Nor does a click there.
    var equationFrame = CGRect.zero
    /// The sizes for the selected image, in global coordinates. A click there doesn't either. They still report where
    /// they are while they fade out.
    var barFrame: CGRect {
        get { selectedPicture == nil ? .zero : lastBarFrame }
        set { lastBarFrame = newValue }
    }
    private var lastBarFrame = CGRect.zero

    /// Keeps the images that are pasted.
    @ObservationIgnored let pictures: PictureStore
    /// Tests have one of their own.
    @ObservationIgnored var board = NSPasteboard.general
    @ObservationIgnored var finish: () -> Void = {}
    /// Tells VoiceOver what happened.
    @ObservationIgnored var announce: (String) -> Void = Announcement.post
    /// Whether all of the page can be seen, once anything moving has settled.
    @ObservationIgnored var fits = true

    @ObservationIgnored let undoManager = UndoManager()
    @ObservationIgnored private var views: [Block.ID: Weak] = [:]
    /// The block that had the caret when the text views were last brought into line.
    @ObservationIgnored private var settled: Block.ID?
    @ObservationIgnored private var lastStep = Step.own
    /// The page just after a typed shortcut took effect, when Backspace takes it back.
    @ObservationIgnored private var expanded: Page?
    /// The line last made by a click. It goes again if the caret leaves it with nothing on it.
    @ObservationIgnored private var opened: Block.ID?
    /// How far across the window the caret keeps to as it moves up and down through blocks.
    @ObservationIgnored private var column: CGFloat?

    /// The `/` whose menu closed because nothing matched. Deleting back to something that does opens it again.
    @ObservationIgnored private var unmatched: (block: Block.ID, start: Int)?

    private struct Weak { weak var view: BlockTextView? }
    /// Typing and deleting go on as one step to undo. Everything else is a step each.
    private enum Step { case typing, deleting, own }

    init(_ card: Card, side: Card.Side, pictures: PictureStore = PictureStore(folder: nil)) {
        self.pictures = pictures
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
        if let menu, menu.query == nil { self.menu?.anchor = view.frameInHost(of: menu.start) }
        aimEquation()
    }

    func unregister(_ view: BlockTextView) {
        if views[view.id]?.view === view { views[view.id] = nil }
    }

    /// Brings the focused text view, if it's there yet, into line with the page.
    private func settle() {
        // Typing can be quicker than SwiftUI, which then sees no change to tell the line it leaves about.
        if let left = settled, left != page.focus, let block = page.blocks.first(where: { $0.id == left }) {
            views[left]?.view?.correct(block.text)
        }
        settled = page.focus
        guard !isInTextDrag, let view = views[page.focus]?.view, view.window != nil else { return }
        // The panel has the keyboard.
        if equation != nil { return view.correct(page.block.text) }
        view.adopt(page.block.text, selection: page.selection, typing: page.typing)
        for (id, other) in views where id != page.focus { other.view?.dropSelection() }
    }

    // MARK: Changes

    static var spring: Animation? {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : PageStyle.spring
    }

    private func change(_ step: Step = .own, _ edit: (inout Page) -> Void) {
        var new = page
        edit(&new)
        guard new != page else { return }
        if new.blocks != page.blocks { remember(as: step) }
        let old = page.blocks.first { $0.id == new.focus }
        defer { announceChange(from: old) }
        // Going on to another line by writing, as Return does, keeps the one it came from.
        if new.focus != opened { opened = nil }
        show(new)
    }

    /// Text views say what's in them themselves, but not that a line has become something else.
    private func announceChange(from old: Block?) {
        guard page.selectedBlocks == nil else { return }
        let kind = page.block.spokenKind
        if let old { if old.spokenKind != kind { announce(kind) } } else if !page.block.kind.hasText { announce("\(kind), selected") }
    }

    private func show(_ new: Page) {
        if new.focus != unmatched?.block { unmatched = nil }
        expanded = nil
        column = nil
        withAnimation(Self.spring) {
            page = new
            followFocus()
        }
        settle()
    }

    private func followFocus() {
        // Selecting blocks moves nothing.
        guard page.selectedBlocks == nil else { return }
        let source = page.block.kind == .equation ? page.focus : nil
        if openSource != source { openSource = source }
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

    func undo() {
        closeEquation()
        step(undoManager.undo) { undoManager.canUndo }
    }

    func redo() {
        closeEquation()
        step(undoManager.redo) { undoManager.canRedo }
    }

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
        if page.selectedBlocks != nil { return typeOverBlocks(string) }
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
            let old = page.blocks.first { $0.id == new.focus }
            show(new)
            expanded = new
            announceChange(from: old)
        }
        if menu != nil { filterMenu() } else if inserted == "/" { openMenu(at: page.selection.lowerBound - 1) } else { reopenMenu() }
    }

    /// Puts in text that wasn't typed, such as from the pasteboard.
    func insert(_ string: String) {
        change { $0.insert(string.replacing("\r\n", with: "\n"), readsEquations: true) }
    }

    func paste() {
        closeMenu()
        switch Pasted(board) {
        case .blocks(let blocks):
            if page.selectedBlocks == nil, page.block.kind.isSource { insert(blocks.copied) } else { change { $0.insert(blocks) } }
        case .images(let images):
            let pictures = images.compactMap(pictures.add)
            guard !pictures.isEmpty else { return NSSound.beep() }
            change { page in pictures.forEach { page.insertWhole(.image($0)) } }
        case .video(let video, let link) where page.selectedBlocks != nil || !page.block.kind.isSource:
            // Undoing it leaves the link as text, for when that's what was wanted.
            let before = page
            insert(link)
            change {
                $0 = before
                $0.insertWhole(.video(video))
            }
        case .video(_, let text), .text(let text): insert(text)
        case nil: break
        }
    }

    // MARK: Equations

    /// Selects the LaTeX of an equation block, or goes on with it.
    func openSource(of id: Block.ID) {
        if isShiftHeld, extendBlocks(to: id) { return }
        deselectBlocks()
        guard let view = views[id]?.view else { return }
        if page.focus != id { moveCaret(to: view, at: view.written.length) } else { settle() }
    }

    /// Opens the equation at a place in a line, to change its LaTeX.
    func openEquation(at place: Int, in id: Block.ID) {
        closeMenu()
        closeEquation()
        guard let block = page.blocks.first(where: { $0.id == id }), let latex = block.text.equation(at: place) else { return }
        let before = page
        page.select(place + 1..<place + 1, in: id)
        open(at: place, latex, before: before)
    }

    private func open(at place: Int, _ latex: String, before: Page?) {
        // A new block's text view says where it is when it arrives.
        equation = OpenEquation(block: page.focus, place: place, latex: latex, anchor: .zero, before: before)
        aimEquation()
    }

    private func aimEquation() {
        guard let equation, let view = views[equation.block]?.view else { return }
        let anchor = view.frameInHost(of: equation.place, length: 1)
        if anchor != equation.anchor { self.equation?.anchor = anchor }
    }

    /// Takes on what's been written in the panel. The page keeps the last LaTeX that could be drawn.
    func write(_ latex: String) {
        guard let equation, equation.latex != latex else { return }
        self.equation?.latex = latex
        guard Latex.problem(in: latex) == nil else { return }
        var new = page
        new.setEquation(at: equation.place, in: equation.block, to: latex)
        withAnimation(Self.spring) { page = new }
        settle()
        aimEquation()
    }

    /// Puts the caret back in the line, after the equation or before it. One that was left empty goes away.
    func closeEquation(isBefore: Bool = false) {
        guard let open = equation else { return }
        equation = nil
        equationFrame = .zero
        let latex = open.latex.trimmingCharacters(in: .whitespacesAndNewlines)
        var new = page
        let place = isBefore ? open.place : open.place + 1
        new.select(place..<place, in: open.block)
        new.setEquation(at: open.place, in: open.block, to: latex.isEmpty ? nil : latex)
        if let before = open.before, before.blocks != new.blocks { registerUndo(to: before) }
        if let problem = Latex.problem(in: latex) { announce("This equation can’t be drawn. \(problem)") }
        lastStep = .own
        show(new)
    }

    /// Closes the menu or an equation, if one is open. Otherwise lets go of the selected blocks.
    func closePopup() -> Bool {
        let isOpen = menu != nil || equation != nil || page.selectedBlocks != nil
        if menu == nil { deselectBlocks() }
        closeMenu()
        closeEquation()
        return isOpen
    }

    // MARK: Images

    /// The image that's selected, unless a block is being dragged.
    var selectedPicture: Block? { drag == nil && page.selectedBlocks == nil && page.block.picture != nil ? page.block : nil }

    func resize(_ id: Block.ID, to size: Picture.Size) { change { $0.resize(id, to: size) } }

    /// Takes away a block without text, wherever the caret is.
    func remove(_ id: Block.ID) {
        guard page.blocks.first(where: { $0.id == id })?.kind.hasText == false else { return }
        change {
            $0.select(0..<0, in: id)
            $0.pressBackspaceAtStart()
        }
    }

    /// Copies the selected image, or the link to the selected video.
    func copyBlock() {
        if let picture = page.block.picture, let data = pictures.data(of: picture) {
            board.write(data, named: picture.file)
        } else if let video = page.block.video {
            board.clearContents()
            board.setString(video.link.absoluteString, forType: .string)
        }
    }

    /// Selects a block without text.
    func selectWhole(_ id: Block.ID) {
        if isShiftHeld, extendBlocks(to: id) { return }
        if let view = views[id]?.view { moveCaret(to: view, at: 0) }
    }

    func toggle(_ style: InlineStyles) {
        change { $0.toggle(style) }
        let blocks = page.selectedBlocks.map { page.blocks[$0].map(\.text) } ?? (page.selection.isEmpty ? [] : [page.block.text[page.selection]])
        let isOn = blocks.isEmpty ? page.typingStyles.contains(style) : blocks.allSatisfy { $0.isAll(style) }
        if let name = style.savedNames.first { announce("\(name.capitalized) \(isOn ? "on" : "off")") }
    }

    /// Moves a block without dragging it.
    func move(_ id: Block.ID, by step: Int) {
        guard let index = page.blocks.firstIndex(where: { $0.id == id }) else { return }
        change { $0.move(id, to: max(1, index + step)) }
        if let index = page.blocks.firstIndex(where: { $0.id == id }) { announce("Moved to line \(index + 1) of \(page.blocks.count)") }
    }

    func delete(_ id: Block.ID) {
        change {
            $0.selectBlocks(from: id, to: id)
            $0.deleteBlocks()
        }
        announce("Deleted")
    }

    func leaveBlock() { change { $0.leaveBlock() } }

    // MARK: Selected blocks

    /// True from pressing the button on some text until it's let go. The text view has to keep the keyboard for that long.
    @ObservationIgnored private var isInTextDrag = false
    /// A drag that started beside the text: where it began, from the top of the page, and how far down the window it is.
    private(set) var band: Band?

    struct Band: Equatable {
        let start: CGFloat
        var pointer: CGFloat
    }

    var isShiftHeld: Bool { NSApp.currentEvent?.modifierFlags.contains(.shift) == true }

    private func selectBlocks(_ edit: (inout Page) -> Void) {
        closeMenu()
        var new = page
        edit(&new)
        guard new != page else { return }
        lastStep = .own
        expanded = nil
        let old = page.selectedBlocks
        page = new
        settle()
        guard new.selectedBlocks != old else { return }
        guard let range = new.selectedBlocks, let head = new.blocks.first(where: { $0.id == new.head }) else { return announce("Nothing selected") }
        announce([head.spokenKind, head.text.spoken, "\(counted(range.count, "block")) selected"].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    func deselectBlocks() { if page.selectedBlocks != nil { selectBlocks { $0.deselectBlocks() } } }

    func selectAllBlocks() { selectBlocks { $0.selectAllBlocks() } }

    /// Selects whole blocks up to one that was clicked with Shift. `false` if that's only the one with the caret in it.
    func extendBlocks(to id: Block.ID) -> Bool {
        guard page.selectedBlocks != nil || id != page.focus else { return false }
        selectBlocks { $0.extendBlocks(to: id) }
        return true
    }

    enum Reach { case up, down, top, bottom }

    /// Which way a key takes the end of a selection.
    static func reach(of command: Selector) -> Reach? {
        switch command {
        case #selector(NSResponder.moveUpAndModifySelection(_:)), #selector(NSResponder.moveLeftAndModifySelection(_:)),
             #selector(NSResponder.moveBackwardAndModifySelection(_:)), #selector(NSResponder.moveWordLeftAndModifySelection(_:)),
             #selector(NSResponder.moveParagraphBackwardAndModifySelection(_:)): .up
        case #selector(NSResponder.moveDownAndModifySelection(_:)), #selector(NSResponder.moveRightAndModifySelection(_:)),
             #selector(NSResponder.moveForwardAndModifySelection(_:)), #selector(NSResponder.moveWordRightAndModifySelection(_:)),
             #selector(NSResponder.moveParagraphForwardAndModifySelection(_:)): .down
        case #selector(NSResponder.moveToBeginningOfDocumentAndModifySelection(_:)): .top
        case #selector(NSResponder.moveToEndOfDocumentAndModifySelection(_:)): .bottom
        default: nil
        }
    }

    func extendBlocks(_ reach: Reach) {
        selectBlocks {
            switch reach {
            case .up: $0.extendBlocks(by: -1)
            case .down: $0.extendBlocks(by: 1)
            case .top: $0.extendBlocks(by: -$0.blocks.count)
            case .bottom: $0.extendBlocks(by: $0.blocks.count)
            }
        }
        showHead()
    }

    /// Scrolls to the end of the selection that's moving, on a page that doesn't fit.
    private func showHead() {
        guard !fits, let block = page.blocks.first(where: { $0.id == page.head }), let row = row(block) else { return }
        if row.upperBound > viewport.maxY { scroll(by: min(row.upperBound - viewport.maxY, row.lowerBound - viewport.minY) + CardFade.height) }
        if row.lowerBound < viewport.minY { scroll(by: row.lowerBound - viewport.minY - CardFade.height) }
    }

    func startTextDrag() {
        deselectBlocks()
        isInTextDrag = true
    }

    /// Once a drag has left the text it began in, whole blocks are selected instead.
    func dragText(from id: Block.ID, to y: CGFloat) {
        let nearest = page.blocks.min { distance(y, to: $0) < distance(y, to: $1) }
        guard let nearest else { return }
        if nearest.id != id {
            selectBlocks { $0.selectBlocks(from: id, to: nearest.id) }
        } else {
            deselectBlocks()
        }
        // The text view only scrolls to its own text.
        if page.selectedBlocks != nil { scroll(by: scrollSpeed(at: y)) }
    }

    func endTextDrag() {
        isInTextDrag = false
        settle()
    }

    /// Selects the blocks that a drag beside the text passes, in global coordinates.
    func dragBand(from start: CGFloat, to y: CGFloat) {
        if band == nil { band = Band(start: start - top, pointer: y) }
        band?.pointer = y
        followBand()
    }

    private func followBand() {
        guard let band else { return }
        let from = band.start + top, reach = min(from, band.pointer)...max(from, band.pointer)
        let passed = page.blocks.filter { row($0)?.overlaps(reach) == true }
        guard let first = passed.first, let last = passed.last else { return deselectBlocks() }
        let isUpwards = band.pointer < from
        selectBlocks { $0.selectBlocks(from: isUpwards ? last.id : first.id, to: isUpwards ? first.id : last.id) }
    }

    func endBand() { band = nil }

    private func distance(_ y: CGFloat, to block: Block) -> CGFloat {
        guard let row = row(block) else { return .infinity }
        return max(row.lowerBound - y, y - row.upperBound, 0)
    }

    func copyBlocks() {
        guard let range = page.selectedBlocks else { return }
        board.write(Array(page.blocks[range]))
        announce("\(counted(range.count, "block")) copied")
    }

    func deleteBlocks() {
        let count = page.selectedBlocks?.count ?? 0
        change { $0.deleteBlocks() }
        announce("\(counted(count, "block")) deleted")
    }

    /// A `/` opens the menu for all of them. Anything else is written in their place.
    private func typeOverBlocks(_ string: String) {
        if let menu, let query = menu.query {
            let commands = EditorCommand.matching(query + string, among: EditorCommand.forBlocks)
            // Closing it would let the next letter wipe out the blocks.
            guard !commands.isEmpty else { return NSSound.beep() }
            self.menu?.query = query + string
            show(commands)
        } else if string == "/" {
            guard let focus = frames[page.focus], let head = frames[page.head] else { return }
            let anchor = CGRect(x: 0, y: head.minY - focus.minY, width: 0, height: head.height)
            withAnimation(nil) { menu = SlashMenu(start: 0, anchor: anchor, query: "", commands: EditorCommand.forBlocks) }
            announceMenu()
        } else {
            insert(string)
        }
    }

    private func handleBlocks(_ command: Selector, _ range: Range<Int>) {
        switch command {
        case #selector(NSResponder.deleteBackward(_:)), #selector(NSResponder.deleteForward(_:)),
             #selector(NSResponder.deleteWordBackward(_:)), #selector(NSResponder.deleteWordForward(_:)),
             #selector(NSResponder.deleteToBeginningOfLine(_:)), #selector(NSResponder.deleteToEndOfLine(_:)),
             #selector(NSResponder.deleteToEndOfParagraph(_:)):
            deleteBlocks()
        case #selector(NSResponder.insertTab(_:)): change { $0.pressTab(isBackwards: false) }
        case #selector(NSResponder.insertBacktab(_:)): change { $0.pressTab(isBackwards: true) }
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveLeft(_:)): moveToEdge(of: range.lowerBound, isStart: true)
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveRight(_:)), #selector(NSResponder.insertNewline(_:)):
            moveToEdge(of: range.upperBound - 1, isStart: false)
        case #selector(NSResponder.moveToBeginningOfDocument(_:)): moveToEdge(of: 0, isStart: true)
        case #selector(NSResponder.moveToEndOfDocument(_:)): moveToEdge(of: page.blocks.count - 1, isStart: false)
        case #selector(NSResponder.cancelOperation(_:)): deselectBlocks()
        default: if let reach = Self.reach(of: command) { extendBlocks(reach) }
        }
    }

    // MARK: Caret

    func select(_ range: Range<Int>, in view: BlockTextView) {
        // The text view goes on selecting its own text, out of sight.
        if isInTextDrag, page.selectedBlocks != nil { return }
        guard page.focus != view.id || page.selection != range || page.selectedBlocks != nil else { return }
        page.select(range, in: view.id)
        if NSApp.currentEvent?.type != .leftMouseDown { followFocus() }
        lastStep = .own
        expanded = nil
        column = nil
        if let unmatched, unmatched.block != view.id || range.lowerBound <= unmatched.start { self.unmatched = nil }
        if let menu, range.lowerBound <= menu.start || !range.isEmpty { closeMenu() } else if menu != nil { filterMenu() }
    }

    /// Takes a click on the card outside its text, in global coordinates. At the bottom of the card, or beside the
    /// gap between two lines, it starts a new line. Anywhere else, the caret goes in the nearest one.
    func click(at point: CGPoint) {
        if isShiftHeld, let nearest = page.blocks.min(by: { distance(point.y, to: $0) < distance(point.y, to: $1) }),
           extendBlocks(to: nearest.id) { return }
        deselectBlocks()
        if point.y < viewport.minY { return clickTitle(column: point.x) }
        if let gap = gap(at: point) { return openLine(at: gap) }
        let nearest = page.blocks.min { distance(from: point, to: $0.id) < distance(from: point, to: $1.id) }
        guard let nearest, let view = views[nearest.id]?.view, let frame = frames[nearest.id] else { return }
        moveCaret(to: view, at: view.offset(y: point.y - frame.minY, column: point.x))
    }

    /// Nothing goes above the title, so a click there is one on it.
    private func clickTitle(column: CGFloat) {
        if let title = views[page.blocks[0].id]?.view { moveCaret(to: title, isAtTop: true, column: column) }
    }

    private func openLine(at gap: Int) {
        // The caret is already on a blank line there.
        if page.focus == opened, page.block.isBlank, page.index == gap || page.index == gap - 1 { return }
        let below = page.blocks.indices.contains(gap) ? page.blocks[gap].id : nil
        makeLine { page in page.openLine(at: page.blocks.firstIndex { $0.id == below } ?? page.blocks.count) }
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
        withAnimation(Self.spring) { followFocus() }
        if page.focus != opened { removeOpenedIfBlank() }
    }

    /// The page as it's saved while it's still being written. Nothing on screen changes, not even a line that a click
    /// has made and that's still blank.
    var draft: [Block] {
        var page = page
        if let equation, page.blocks.first(where: { $0.id == equation.block })?.text.equation(at: equation.place)?.isEmpty == true {
            page.setEquation(at: equation.place, in: equation.block, to: nil)
        }
        if let opened { page.removeBlank(opened) }
        return page.blocks
    }

    /// The page as it's to be saved.
    func finished() -> [Block] {
        closeEquation()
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
        let old = page.focus
        show(new)
        if page.focus != old, !page.block.kind.hasText { announce("\(page.block.spokenKind), selected") }
    }

    /// How far a gap reaches over the lines on either side of it, as some gaps are too small to hit.
    private static let gapReach: CGFloat = 6

    /// Where on the page a click starts a new line, if it does.
    private func gap(at point: CGPoint) -> Int? {
        let count = page.blocks.count
        // A long page can go on out of sight past the end of the card.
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

    /// The top and bottom of a block, with any box it's in. A separator is too thin to hit by itself.
    private func edges(_ index: Int) -> (top: CGFloat, bottom: CGFloat)? {
        let blocks = page.blocks, block = blocks[index]
        guard let row = row(block) else { return nil }
        if block.kind == .separator { return (row.lowerBound - SeparatorLine.reach, row.upperBound + SeparatorLine.reach) }
        guard block.decoration == .block else { return (row.lowerBound, row.upperBound) }
        let startsBox = index == 0 || blocks[index - 1].decoration != .block
        let endsBox = index + 1 == blocks.count || blocks[index + 1].decoration != .block
        return (row.lowerBound - (startsBox ? PageStyle.blockEnds : 0), row.upperBound + (endsBox ? PageStyle.blockEnds : 0))
    }

    /// The top and bottom of a block by itself.
    private func row(_ block: Block) -> ClosedRange<CGFloat>? {
        guard let frame = frames[block.id] else { return nil }
        let padding = block.kind == .code ? PageStyle.codePadding : 0
        return frame.minY - padding...frame.maxY + padding
    }

    // MARK: Moving blocks

    /// The blocks in the order they'd have if the one being dragged were dropped now.
    var arranged: [Block] {
        guard let drag else { return page.blocks }
        var page = page
        page.move(drag.ids, to: drag.index)
        return page.blocks
    }

    /// How far down the page the block in the hand is held, or the first of them.
    var liftedTop: CGFloat? { drag.map { $0.pointer - $0.grip - top } }

    /// The part of the page that's in sight while a block is dragged, or `nil` when all of it is.
    var visible: ClosedRange<CGFloat>? {
        guard drag != nil, !fits, viewport.height > 0 else { return nil }
        return viewport.minY - top...viewport.maxY - top
    }

    /// Follows the pointer over the page, in global coordinates. `nil` once it has left.
    func hover(at point: CGPoint?) {
        guard drag == nil else { return }
        let nearest = point.flatMap { point in
            page.blocks.compactMap { block in
                row(block).map { (id: block.id, distance: max($0.lowerBound - point.y, point.y - $0.upperBound, 0)) }
            }.min { $0.distance < $1.distance }
        }
        let id = nearest.flatMap { $0.distance <= Spacing.sm ? $0.id : nil }
        if hovered != id { hovered = id }
    }

    /// Takes all of the selected blocks along with one of them.
    /// - Parameter y: How far down the window the pointer is.
    func pickUp(_ id: Block.ID, at y: CGFloat) {
        // The title stays where it is.
        guard let grabbed = page.blocks.firstIndex(where: { $0.id == id }), grabbed > 0 else { return }
        if page.selectedBlocks?.contains(grabbed) == false { deselectBlocks() }
        let moving = page.selectedBlocks.map { max(1, $0.lowerBound)..<$0.upperBound } ?? grabbed..<grabbed + 1, index = moving.lowerBound
        guard let row = row(page.blocks[index]) else { return }
        closeMenu()
        closeEquation()
        let heights = page.blocks.map { block in (block.id, self.row(block).map { $0.upperBound - $0.lowerBound } ?? 0) }
        drag = BlockDrag(
            id: id, ids: page.blocks[moving].map(\.id), grip: y - row.lowerBound, pageTop: top, heights: Dictionary(uniqueKeysWithValues: heights),
            pointer: y, index: index
        )
    }

    func carry(to y: CGFloat) {
        guard drag != nil else { return }
        drag?.pointer = y
        aim()
    }

    /// Makes room for the block wherever its place on the page would be nearest to where it's held.
    private func aim() {
        guard let drag, let block = page.blocks.first(where: { $0.id == drag.id }) else { return }
        let moving = page.blocks.filter { drag.ids.contains($0.id) }
        // The card stays centred as the blocks change its height, which mustn't change the answer. One that
        // doesn't fit keeps its height, but scrolls.
        let held = drag.pointer - drag.grip - (fits ? drag.pageTop : top)
        let others = page.blocks.filter { !drag.ids.contains($0.id) }
        // Worked out from the blocks as they were, as they move and change size while they make room.
        let places = (block.kind.canBeTitle && moving.count == 1 ? 0 : 1)...max(1, others.count)
        let distances = places.map { index in
            var blocks = others
            blocks.insert(contentsOf: moving, at: index)
            let rows = PageMetrics(blocks).rows(blocks.map { drag.heights[$0.id] ?? 0 })
            return (index: index, distance: abs(rows[index].lowerBound - held))
        }
        guard let index = distances.min(by: { $0.distance < $1.distance })?.index, index != drag.index else { return }
        withAnimation(Self.spring) { self.drag?.index = index }
    }

    func drop() {
        guard let drag else { return }
        withAnimation(Self.spring) { self.drag = nil }
        lastStep = .own
        change { $0.move(drag.ids, to: drag.index) }
    }

    /// How far to scroll each frame, when a block or the end of a selection is held near the top or bottom of a page that doesn't fit.
    var scrollSpeed: CGFloat {
        (drag?.pointer ?? band?.pointer).map(scrollSpeed) ?? 0
    }

    private func scrollSpeed(at pointer: CGFloat) -> CGFloat {
        guard !fits else { return 0 }
        let reach: CGFloat = 40
        let above = viewport.minY + reach - pointer
        let below = pointer - (viewport.maxY - reach)
        if below > 0 { return min(1, below / reach) * 10 }
        if above > 0 { return -min(1, above / reach) * 10 }
        return 0
    }

    func scrollWithDrag() {
        guard scroll(by: scrollSpeed) else { return }
        aim()
        followBand()
    }

    /// Returns whether there was anything left to scroll to.
    @discardableResult
    private func scroll(by distance: CGFloat) -> Bool {
        guard let scroll = views.values.lazy.compactMap({ $0.view?.pageScroll }).first, let content = scroll.documentView else { return false }
        let clip = scroll.contentView
        let y = max(0, min(clip.bounds.minY + distance, content.frame.height - clip.bounds.height))
        guard y != clip.bounds.minY else { return false }
        clip.scroll(to: CGPoint(x: clip.bounds.minX, y: y))
        scroll.reflectScrolledClipView(clip)
        return true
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
        let index = page.index + step
        return page.blocks.indices.contains(index) ? views[page.blocks[index].id]?.view : nil
    }

    private func moveToEdge(of index: Int, isStart: Bool) {
        let block = page.blocks[index], offset = isStart ? 0 : block.text.length
        var new = page
        new.select(offset..<offset, in: block.id)
        move(to: new)
    }

    // MARK: Keys

    /// Does what a key asks for. Returns `false` to leave it to the text view.
    func handle(_ command: Selector, in view: BlockTextView) -> Bool {
        if menu != nil, handleInMenu(command) { return true }
        if let range = page.selectedBlocks {
            handleBlocks(command, range)
            return true
        }
        // Until the new block's own text view arrives, everything is for the page.
        let isStale = view.id != page.focus
        let block = page.block, selection = page.selection
        switch command {
        case #selector(NSResponder.insertNewline(_:)):
            change { $0.pressReturn() }
        case #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            if !block.kind.hasText { change { $0.pressReturn() } } else if !isStale { view.breakLine() }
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
                follow("")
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
            } else {
                return false
            }
            self.column = column
        case #selector(NSResponder.moveLeft(_:)) where selection == 0..<0 && page.index > 0:
            moveToEdge(of: page.index - 1, isStart: false)
        case #selector(NSResponder.moveRight(_:)) where selection.isEmpty:
            var new = page
            if new.leaveInlineCode() {
                show(new)
            } else if selection.lowerBound == block.text.length, page.index + 1 < page.blocks.count {
                moveToEdge(of: page.index + 1, isStart: true)
            } else {
                return isStale
            }
        case #selector(NSResponder.moveToBeginningOfDocument(_:)):
            moveToEdge(of: 0, isStart: true)
        case #selector(NSResponder.moveToEndOfDocument(_:)):
            moveToEdge(of: page.blocks.count - 1, isStart: false)
        case #selector(NSResponder.cancelOperation(_:)):
            finish()
        default:
            return isStale
        }
        return true
    }

    // MARK: Menu

    private func openMenu(at start: Int) {
        unmatched = nil
        guard !page.block.kind.isSource, start >= 0, start == 0 || page.block.text[start - 1..<start].isBlank,
              !page.block.text.styles(before: start + 1).contains(.code) else { return }
        // A new block's text view says where it is when it arrives.
        let anchor = views[page.focus]?.view?.frameInHost(of: start) ?? .zero
        withAnimation(nil) { menu = SlashMenu(start: start, anchor: anchor, commands: EditorCommand.offered(inTitle: page.isInTitle, isStyled: !page.typingStyles.isEmpty)) }
        announceMenu()
    }

    /// The commands that match what's typed after a `/`. `nil` if the `/` is gone, or the caret isn't after it.
    private func commands(after start: Int) -> [EditorCommand]? {
        let caret = page.selection.lowerBound, text = page.block.text
        guard caret > start, text.length > start, text[start..<start + 1].string == "/" else { return nil }
        return EditorCommand.matching(text[start + 1..<caret].string, inTitle: page.isInTitle, isStyled: !page.typingStyles.isEmpty)
    }

    /// Narrows the menu to what's typed after the `/`, and closes it when nothing is left.
    private func filterMenu() {
        guard let menu else { return }
        if let query = menu.query { return show(EditorCommand.matching(query, among: EditorCommand.forBlocks)) }
        guard let commands = commands(after: menu.start) else { return closeMenu() }
        guard !commands.isEmpty else {
            closeMenu()
            unmatched = (page.focus, menu.start)
            return
        }
        show(commands)
    }

    private func show(_ commands: [EditorCommand]) {
        guard commands != menu?.commands else { return }
        menu?.commands = commands
        menu?.selected = 0
        announceMenu()
    }

    /// The keyboard stays in the text, so VoiceOver wouldn't notice the menu by itself.
    private func announceMenu() {
        if let menu { announce("\(menu.commands[menu.selected].name), \(menu.selected + 1) of \(menu.commands.count)") }
    }

    /// Opens the menu again once enough of what didn't match has been deleted.
    private func reopenMenu() {
        guard let unmatched else { return }
        guard unmatched.block == page.focus, let commands = commands(after: unmatched.start) else { return self.unmatched = nil }
        guard !commands.isEmpty else { return }
        openMenu(at: unmatched.start)
        filterMenu()
    }

    func closeMenu() {
        unmatched = nil
        if menu != nil { menu = nil }
        menuFrame = .zero
    }

    func highlight(_ index: Int) {
        if menu?.selected != index { menu?.selected = index }
    }

    func choose(_ command: EditorCommand) {
        guard let menu else { return }
        closeMenu()
        var equation: Int?
        change {
            if menu.query == nil { $0.delete(menu.start..<$0.selection.upperBound) }
            if command == .inlineEquation { equation = $0.insertEquation() } else { command.apply(to: &$0) }
        }
        if let equation { open(at: equation, "", before: nil) }
    }

    private func handleInMenu(_ command: Selector) -> Bool {
        guard let menu else { return false }
        switch command {
        case #selector(NSResponder.moveUp(_:)):
            highlight((menu.selected + menu.commands.count - 1) % menu.commands.count)
            announceMenu()
        case #selector(NSResponder.moveDown(_:)):
            highlight((menu.selected + 1) % menu.commands.count)
            announceMenu()
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            choose(menu.commands[menu.selected])
        case #selector(NSResponder.cancelOperation(_:)):
            closeMenu()
        case #selector(NSResponder.deleteBackward(_:)) where menu.query != nil:
            if menu.query?.isEmpty == false {
                self.menu?.query?.removeLast()
                filterMenu()
            } else {
                closeMenu()
            }
        default:
            return false
        }
        return true
    }
}
