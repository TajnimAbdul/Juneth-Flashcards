import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Where the learner writes to the tutor. It grows with what's in it, up to a point. ⌘Return sends, as Return
/// starts a new line. It's AppKit's, as SwiftUI's own field doesn't take images that are pasted, and draws code and
/// equations as they're written. The draft itself is Markdown.
struct Composer: NSViewRepresentable {
    @Binding var text: String
    let look: ChatLook
    @Binding var isFocused: Bool
    let send: () -> Void
    /// Escape. While the `/` menu or an equation is open, it only closes that.
    let leave: () -> Void
    let addImages: ([Data]) -> Void
    /// The `/` menu, which has the arrows and Return while it's open.
    let commands: ChatCommands
    let run: (ChatCommand) -> Void
    let equations: ChatEquation
    /// A question that the app has put in, which is written out letter by letter.
    var typed: TypedQuestion?
    /// What its letters turn to in the air.
    var hopColors: [NSColor] = []

    static let tallest: CGFloat = 240

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let field = Field()
        field.delegate = context.coordinator
        field.show(look)
        field.setAccessibilityLabel("Message to the tutor")
        field.coordinator = context.coordinator
        commands.field = field
        equations.field = field
        field.equations = equations
        field.registerForDraggedTypes([.fileURL, .png, .tiff])
        let scroll = NSScrollView()
        scroll.documentView = field
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = .none
        // For the letters that hop out of it. What's scrolled is still cut off.
        scroll.clipsToBounds = false
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let field = scroll.documentView as? Field else { return }
        field.show(look)
        // Not as it's written, which the field has already drawn.
        if context.coordinator.known != text {
            context.coordinator.known = text
            field.load(text)
        }
        if let typed, typed.id != context.coordinator.lastTyped {
            context.coordinator.lastTyped = typed.id
            if typed.isFresh, typed.text == text, !context.environment.accessibilityReduceMotion { field.writeOut(typed, colors: hopColors) }
        }
        // Only as it changes, or it would take the keyboard back from an answer that's being selected.
        guard isFocused != context.coordinator.wasFocused, let window = field.window else { return }
        context.coordinator.wasFocused = isFocused
        if isFocused != (window.firstResponder === field) { window.makeFirstResponder(isFocused ? field : nil) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: NSScrollView, context: Context) -> CGSize? {
        let width = proposal.width.map { $0.isFinite ? max(40, $0) : 300 } ?? 300
        guard let field = scroll.documentView as? Field else { return nil }
        return CGSize(width: width, height: min(Self.tallest, field.height(for: width)))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: Composer
        var wasFocused = false
        /// The draft as the field last had it.
        var known = ""
        var lastTyped: TypedQuestion.ID?

        init(_ parent: Composer) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let field = notification.object as? Field else { return }
            changed(field)
            parent.commands.textChanged()
        }

        func changed(_ field: Field) {
            known = field.markdown
            if parent.text != known { parent.text = known }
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
            if handleInMenu(selector) || (textView as? Field)?.handle(selector) == true { return true }
            switch selector {
            case #selector(NSResponder.cancelOperation):
                parent.leave()
                return true
            default:
                return false
            }
        }
    }
}
