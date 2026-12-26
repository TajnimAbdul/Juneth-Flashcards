import AppKit
import SwiftUI

/// Searches every deck from the home screen's top bar. Escape clears it.
///
/// It's a button until it's being typed in, and only then has a text field. macOS gives the keyboard to the first field in
/// a window, so it would take the arrow keys from the carousel, and the typing from a tile that's being named.
struct SearchField: View {
    @Binding var text: String
    @Binding var isTyping: Bool

    @State private var isHovered = false

    private static let prompt = "Search all decks"

    var body: some View {
        HStack(spacing: 0) {
            if isTyping {
                withIcon {
                    TypingField(text: $text, name: Self.prompt, stop: { isTyping = false })
                        // The field would draw the prompt itself a point higher, so it would jump as the typing starts.
                        .background { if text.isEmpty { label.accessibilityHidden(true) } }
                }
            } else {
                // Not a tap gesture: in the title bar, macOS keeps clicks on anything but a control for moving the window.
                Button { isTyping = true } label: {
                    withIcon {
                        label
                        shortcut
                    }
                }
                    .buttonStyle(.plain)
                    .accessibilityLabel(text.isEmpty ? Self.prompt : "\(Self.prompt), \(text)")
            }
            if !text.isEmpty {
                Button("Clear search", systemImage: "xmark") { text = "" }
                    .labelStyle(.iconOnly)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.inkMuted)
                    .buttonStyle(QuietCircleButtonStyle(diameter: 22))
                    .padding(.trailing, 6)
            }
        }
        .frame(width: 240, height: TitleBar.controlHeight)
        .glassCapsule()
        .onClickOutside(ignoring: []) { isTyping = false }
        .background {
            Button("Search") { isTyping = true }
                .keyboardShortcut("f")
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onHover { isHovered = $0 }
        .help("Search")
    }

    /// Shows under the pointer. It leaves with the button when the typing starts.
    private var shortcut: some View {
        Text("⌘F")
            .textStyle(.mono.face(.system))
            .foregroundStyle(Color.inkMuted)
            .fixedSize()
            .opacity(isHovered ? 1 : 0)
            .animation(Motion.state, value: isHovered)
            .accessibilityHidden(true)
    }

    /// Fills the capsule, so all of it can be clicked.
    private func withIcon(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.ink)
                .accessibilityHidden(true)
            content()
        }
        .padding(.leading, 14)
        .padding(.trailing, text.isEmpty ? 14 : Spacing.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
    }

    private var label: some View {
        Text(text.isEmpty ? Self.prompt : text)
            .font(Font(TextStyle.body.nsFont))
            .foregroundStyle(text.isEmpty ? Color.inkMuted : .ink)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A text field that takes the keyboard as it comes on screen. SwiftUI's own doesn't when a click brought it up: it
/// ignores the first request for focus, so it had to be clicked again.
private struct TypingField: NSViewRepresentable {
    @Binding var text: String
    /// Read out by VoiceOver.
    let name: String
    /// Called when the keyboard goes elsewhere, and on Escape, which clears the text too.
    let stop: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.font = TextStyle.body.nsFont
        field.textColor = NSColor(Color.ink)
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
            guard notification.userInfo?["NSTextMovement"] as? Int != NSTextMovement.return.rawValue else { return }
            parent.stop()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.cancelOperation) else { return false }
            parent.text = ""
            parent.stop()
            return true
        }
    }
}
