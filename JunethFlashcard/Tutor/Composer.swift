import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Where the learner writes to the tutor. It grows with what's in it, up to a point. ⌘Return sends, as Return
/// starts a new line. It's AppKit's, as SwiftUI's own field doesn't take images that are pasted.
struct Composer: NSViewRepresentable {
    @Binding var text: String
    let look: ChatLook
    @Binding var isFocused: Bool
    let send: () -> Void
    /// Escape, also while the `/` menu is open.
    let leave: () -> Void
    let addImages: ([Data]) -> Void
    /// The `/` menu, which has the arrows and Return while it's open.
    let commands: ChatCommands
    let run: (ChatCommand) -> Void

    static let tallest: CGFloat = 148

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let field = Field()
        field.delegate = context.coordinator
        field.isRichText = false
        field.drawsBackground = false
        field.allowsUndo = true
        field.font = look.body.nsFont
        field.textContainerInset = CGSize(width: 0, height: 2)
        field.textContainer?.lineFragmentPadding = 0
        field.textContainer?.widthTracksTextView = true
        field.isVerticallyResizable = true
        field.autoresizingMask = .width
        // In code and maths, they get in the way.
        field.isAutomaticQuoteSubstitutionEnabled = false
        field.isAutomaticDashSubstitutionEnabled = false
        field.isAutomaticTextReplacementEnabled = false
        field.setAccessibilityLabel("Message to the tutor")
        field.coordinator = context.coordinator
        commands.field = field
        field.registerForDraggedTypes([.fileURL, .png, .tiff])
        let scroll = NSScrollView()
        scroll.documentView = field
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = .none
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let field = scroll.documentView as? Field else { return }
        if field.string != text { field.string = text }
        field.font = look.body.nsFont
        field.textColor = look.ink.nsColor
        field.insertionPointColor = look.ink.nsColor
        field.typingAttributes = [.font: look.body.nsFont, .foregroundColor: look.ink.nsColor]
        // Only as it changes, or it would take the keyboard back from an answer that's being selected.
        guard isFocused != context.coordinator.wasFocused, let window = field.window else { return }
        context.coordinator.wasFocused = isFocused
        if isFocused != (window.firstResponder === field) { window.makeFirstResponder(isFocused ? field : nil) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: NSScrollView, context: Context) -> CGSize? {
        let width = proposal.width.map { $0.isFinite ? max(40, $0) : 300 } ?? 300
        // Something after the last line's break, so that line counts too.
        let text = text.isEmpty || text.hasSuffix("\n") ? text + " " : text
        let bounds = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: look.body.nsFont]
        )
        return CGSize(width: width, height: min(Self.tallest, ceil(bounds.height) + 4))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: Composer
        var wasFocused = false

        init(_ parent: Composer) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextView else { return }
            parent.text = field.string
            parent.commands.textChanged()
        }

        func textViewDidChangeSelection(_ notification: Notification) { parent.commands.follow() }

        private func handleInMenu(_ selector: Selector) -> Bool {
            let commands = parent.commands
            guard commands.isOpen else { return false }
            switch selector {
            case #selector(NSResponder.moveUp): commands.move(by: -1)
            case #selector(NSResponder.moveDown): commands.move(by: 1)
            case #selector(NSResponder.moveRight):
                // Only for what has an arrow. Otherwise the caret moves.
                guard case .group = commands.commands[commands.selected] else { return false }
                parent.run(commands.commands[commands.selected])
            case #selector(NSResponder.moveLeft): return commands.goBack()
            case #selector(NSResponder.insertNewline), #selector(NSResponder.insertTab): parent.run(commands.commands[commands.selected])
            default: return false
            }
            return true
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if handleInMenu(selector) { return true }
            switch selector {
            case #selector(NSResponder.cancelOperation):
                parent.leave()
                return true
            default:
                return false
            }
        }
    }

    final class Field: NSTextView {
        weak var coordinator: Coordinator?
        /// Tests have one of their own.
        var board = NSPasteboard.general

        /// ⌘Return sends, and only from here, as it means something else in code on a card.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard window?.firstResponder === self, event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
                  event.keyCode == 36 || event.keyCode == 76 else { return super.performKeyEquivalent(with: event) }
            coordinator?.parent.send()
            return true
        }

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
            Task { coordinator?.parent.isFocused = false }
            return super.resignFirstResponder()
        }

        override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { super.readablePasteboardTypes + [.fileURL, .png, .tiff] }

        override func paste(_ sender: Any?) {
            if take(board) { return }
            // Without its styles.
            if let text = board.string(forType: .string) { insertText(text, replacementRange: selectedRange()) }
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
