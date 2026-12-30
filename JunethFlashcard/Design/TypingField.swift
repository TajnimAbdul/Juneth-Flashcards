import AppKit
import SwiftUI

/// A text field that takes the keyboard as it comes on screen. SwiftUI's own doesn't when a click brought it up: it
/// ignores the first request for focus, so it had to be clicked again.
struct TypingField: NSViewRepresentable {
    @Binding var text: String
    /// Read out by VoiceOver.
    let name: String
    var font = TextStyle.body.nsFont
    var color = Color.ink
    /// Called when the keyboard goes elsewhere, and on Escape, unless `cancel` is there for that.
    let stop: () -> Void
    /// Called on Return, which leaves the text selected.
    var submit: () -> Void = {}
    /// Called on Escape, which clears the text if this is `nil`.
    var cancel: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.font = font
        field.textColor = NSColor(color)
        field.cell?.setAccessibilityLabel(name)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.stringValue = text
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: TypingField

        init(_ parent: TypingField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            // Return ends it too, but leaves the text selected, ready for another search.
            let isReturn = notification.userInfo?["NSTextMovement"] as? Int == NSTextMovement.return.rawValue
            if isReturn { parent.submit() } else { parent.stop() }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.cancelOperation) else { return false }
            if let cancel = parent.cancel {
                cancel()
            } else {
                parent.text = ""
                parent.stop()
            }
            return true
        }
    }
}
