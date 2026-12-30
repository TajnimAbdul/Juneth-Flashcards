import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Where the learner writes to the tutor. It grows with what's in it, up to a point. Return sends, and Shift-Return starts
/// a new line. It's AppKit's, as SwiftUI's own field doesn't take images that are pasted.
struct Composer: NSViewRepresentable {
    @Binding var text: String
    let look: ChatLook
    @Binding var isFocused: Bool
    let send: () -> Void
    /// Escape.
    let leave: () -> Void
    let addImages: ([Data]) -> Void

    static let tallest: CGFloat = 132
    private static let style = TextStyle.body

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let field = Field()
        field.delegate = context.coordinator
        field.isRichText = false
        field.drawsBackground = false
        field.allowsUndo = true
        field.font = Self.style.nsFont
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
        field.textColor = look.ink.nsColor
        field.insertionPointColor = look.ink.nsColor
        field.typingAttributes = [.font: Self.style.nsFont, .foregroundColor: look.ink.nsColor]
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
            attributes: [.font: Self.style.nsFont]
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
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline):
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                } else {
                    parent.send()
                }
                return true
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
