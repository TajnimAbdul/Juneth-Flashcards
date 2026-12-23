import AppKit
import SwiftUI

/// Text on a card that can be typed over where it stands. Nothing moves when editing starts or ends.
struct EditableText: View {
    /// What the text is, for VoiceOver.
    let label: String
    let text: String
    /// Where typing goes. `nil` shows plain text.
    let edits: Binding<String>?
    let style: TextStyle
    let color: Color
    /// Shown while the editor is empty.
    let prompt: String
    /// Whether this text gets the caret when editing starts.
    var startsWithCaret = false
    /// Code runs on past the edge instead of wrapping, and is kept exactly as typed.
    var isCode = false
    let finish: () -> Void

    var body: some View {
        if let edits {
            TextEditorView(
                label: label,
                text: edits,
                style: style,
                color: color,
                startsWithCaret: startsWithCaret,
                isCode: isCode,
                finish: finish
            )
                .alignmentGuide(.firstTextBaseline) { _ in style.nsFont.ascender.rounded() }
                // The same padding `textStyle(_:)` adds. A text view rounds its own inset, which would show.
                .padding(.vertical, style.extraLeading / 2)
                .overlay(alignment: .topLeading) {
                    if edits.wrappedValue.isEmpty {
                        Text(prompt)
                            .textStyle(style)
                            .foregroundStyle(color.opacity(0.5))
                            .fixedSize()
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .pointerStyle(.horizontalText)
                .transition(.identity)
        } else {
            Text(text).textStyle(style).foregroundStyle(color).transition(.identity)
        }
    }
}

/// A plain text view with its lines set as `textStyle(_:)` sets those of `Text`. SwiftUI's own editor insets
/// its text, which would shift it, and may turn the quotes in code into curly ones.
struct TextEditorView: NSViewRepresentable {
    let label: String
    @Binding var text: String
    let style: TextStyle
    let color: Color
    let startsWithCaret: Bool
    let isCode: Bool
    let finish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> CaretTextView {
        // TextKit 2 spaces lines as `Text` does. TextKit 1 makes a line taller for one arrow or symbol.
        let view = CaretTextView(usingTextLayoutManager: true)
        view.startsWithCaret = startsWithCaret
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.isVerticallyResizable = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = !isCode
        view.setAccessibilityLabel(label)
        if isCode {
            view.textContainer?.size = CaretTextView.unlimited
            view.isAutomaticQuoteSubstitutionEnabled = false
            view.isAutomaticDashSubstitutionEnabled = false
            view.isAutomaticTextReplacementEnabled = false
            view.isAutomaticSpellingCorrectionEnabled = false
            view.isContinuousSpellCheckingEnabled = false
            view.isGrammarCheckingEnabled = false
        }
        view.string = text
        view.setLook(style, color)
        return view
    }

    func updateNSView(_ view: CaretTextView, context: Context) {
        context.coordinator.editor = self
        if view.string != text { view.string = text }
        view.setLook(style, color)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: CaretTextView, context: Context) -> CGSize? {
        guard isCode else { return view.size(width: proposal.width) }
        var size = view.size(width: nil)
        size.width = max(size.width, proposal.width ?? 0)
        return size
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var editor: TextEditorView
        /// Its own, as the window's would hold on to edits made to views that are gone.
        private let undo = UndoManager()

        init(_ editor: TextEditorView) { self.editor = editor }

        func undoManager(for view: NSTextView) -> UndoManager? { undo }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            editor.text = view.string
        }

        func textView(_ view: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.cancelOperation(_:)): editor.finish()
            case #selector(NSResponder.insertTab(_:)) where !editor.isCode: view.window?.selectKeyView(following: view)
            case #selector(NSResponder.insertBacktab(_:)): view.window?.selectKeyView(preceding: view)
            default: return false
            }
            return true
        }
    }
}

final class CaretTextView: NSTextView {
    static let unlimited = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)

    var startsWithCaret = false
    private var look: (style: TextStyle, color: Color)?
    /// How much lower a line comes out than one of `Text`.
    private var shortfall: CGFloat = 0

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard startsWithCaret, let window else { return }
        startsWithCaret = false
        window.makeFirstResponder(self)
        setSelectedRange(NSRange(location: string.utf16.count, length: 0))
        scrollToCaretAfterLayout()
    }

    /// The original only scrolls a scroll view of the text's own. This one's belongs to the card.
    override func scrollRangeToVisible(_ range: NSRange) {
        guard let layout = textLayoutManager, let content = layout.textContentManager,
              let start = content.location(layout.documentRange.location, offsetBy: range.location),
              let end = content.location(start, offsetBy: range.length),
              let place = NSTextRange(location: start, end: end) else { return }
        layout.ensureLayout(for: layout.documentRange)
        layout.enumerateTextSegments(in: place, type: .standard, options: .rangeNotRequired) { _, segment, _, _ in
            scrollToVisible(segment.insetBy(dx: -1, dy: -Spacing.sm))
            return false
        }
    }

    /// Typing scrolls to the caret before the view has grown to hold a new line, so this does it again after.
    override func setFrameSize(_ size: NSSize) {
        let hasGrown = size.height > frame.height
        super.setFrameSize(size)
        if hasGrown, window?.firstResponder === self { scrollToCaretAfterLayout() }
    }

    private func scrollToCaretAfterLayout() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            scrollRangeToVisible(selectedRange())
        }
    }

    func setLook(_ style: TextStyle, _ color: Color) {
        guard look?.style != style || look?.color != color else { return }
        look = (style, color)
        let font = style.nsFont
        // `Text` rounds up the whole height of a line in the system font. TextKit rounds its two parts.
        shortfall = style.face == .system
            ? (font.ascender - font.descender).rounded(.up) - font.ascender.rounded() + font.descender.rounded()
            : 0
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = style.extraLeading + shortfall
        // How `Text` breaks lines.
        paragraph.lineBreakStrategy = .standard
        let ink = NSColor(color)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: ink, .tracking: style.tracking, .paragraphStyle: paragraph
        ]
        defaultParagraphStyle = paragraph
        typingAttributes = attributes
        textStorage?.setAttributes(attributes, range: NSRange(location: 0, length: string.utf16.count))
        insertionPointColor = ink
        // The system's selection colour suits the app's appearance, which a deck's colours can go against.
        selectedTextAttributes = [.backgroundColor: ink.withAlphaComponent(0.2)]
    }

    /// The space the text takes up at a width. `nil` keeps each line whole.
    func size(width: CGFloat?) -> CGSize {
        guard let textContainer, let textLayoutManager else { return .zero }
        let current = textContainer.size
        let measured = CGSize(width: width ?? Self.unlimited.width, height: Self.unlimited.height)
        if measured.width != current.width { textContainer.size = measured }
        defer { if measured.width != current.width { textContainer.size = current } }
        textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
        let used = textLayoutManager.usageBoundsForTextContainer
        return CGSize(width: width ?? ceil(used.width), height: ceil(used.height + shortfall))
    }
}
