import AppKit
import SwiftUI

/// The tutor's system prompt, as a page on its own card. It's drawn from its Markdown, which shows as it was written only while
/// it's being edited.
struct PromptSettings: View {
    let isEditing: Bool

    /// `nil` for the standard one.
    @AppStorage(TutorPrompt.storageKey) private var prompt: String?
    @Environment(\.settingsLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            HStack(spacing: Spacing.lg) {
                Text("How the tutor should teach you.").textStyle(.bodySmall.face(look.face)).foregroundStyle(look.muted)
                Spacer(minLength: 0)
                Button { prompt = nil } label: { Text("Reset").settingCapsule() }
                    .buttonStyle(.plain)
                    .disabled(prompt == nil)
                    .help("Go back to the system prompt that came with the app")
            }
            if let page = look.page {
                if isEditing {
                    PromptEditor(text: Binding { prompt ?? TutorPrompt.standard } set: { prompt = $0 == TutorPrompt.standard ? nil : $0 }, look: page)
                        // One that's been cleared would be the standard one anyway.
                        .onDisappear { if let prompt, TutorPrompt.isBlank(prompt) { self.prompt = nil } }
                } else {
                    let shown = prompt.flatMap { TutorPrompt.isBlank($0) ? nil : $0 } ?? TutorPrompt.standard
                    ChatText(markdown: shown, look: page, hasLinks: false)
                        // As on any other card, a drag moves it.
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("System prompt text")
                        .accessibilityValue(shown)
                }
            }
        }
        .preference(key: IsTypingSetting.self, value: isEditing)
    }
}

/// Plain text in the body style of a card, so Markdown stays as it's typed: there's no `/` menu and there are no shortcuts for
/// styles. It's as tall as its text, and the card it's on scrolls.
private struct PromptEditor: NSViewRepresentable {
    @Binding var text: String
    let look: ChatLook

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.string = text
        field.show(look)
        field.delegate = context.coordinator
        field.setAccessibilityLabel("System prompt")
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        field.show(look)
        guard field.string != text, !field.hasMarkedText() else { return }
        // Such as with Reset.
        context.coordinator.undoManager.removeAllActions()
        field.string = text
        field.setSelectedRange(NSRange(location: 0, length: 0))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: Field, context: Context) -> CGSize? {
        let width = proposal.width.map { $0.isFinite ? max(40, $0) : 400 } ?? 400
        return CGSize(width: width, height: max(Field.leastHeight, field.height(for: width)))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PromptEditor
        /// Its own, or the window would still have its steps after it's gone.
        let undoManager = UndoManager()

        init(_ parent: PromptEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextView else { return }
            parent.text = field.string
        }

        func undoManager(for view: NSTextView) -> UndoManager? { undoManager }
    }

    final class Field: NSTextView {
        /// Room to click in when there's little text.
        static let leastHeight: CGFloat = 120

        /// The view doesn't hold on to it by itself.
        private var ownStorage: NSTextStorage?
        private var look: ChatLook?
        private let caretGlide = CaretGlide()
        /// True from a change until there's room for it, which comes with SwiftUI's next update.
        private var hasChanged = false

        init() {
            let storage = NSTextStorage(), layout = NSLayoutManager(), container = NSTextContainer(size: CGSize(width: 400, height: CGFloat.greatestFiniteMagnitude))
            storage.addLayoutManager(layout)
            layout.addTextContainer(container)
            container.lineFragmentPadding = 0
            container.widthTracksTextView = true
            super.init(frame: .zero, textContainer: container)
            ownStorage = storage
            isRichText = false
            importsGraphics = false
            usesFontPanel = false
            allowsUndo = true
            drawsBackground = false
            textContainerInset = .zero
            isVerticallyResizable = false
            isHorizontallyResizable = false
            // They'd change Markdown, such as the three dashes of a line.
            isAutomaticQuoteSubstitutionEnabled = false
            isAutomaticDashSubstitutionEnabled = false
            isAutomaticTextReplacementEnabled = false
        }

        override init(frame: NSRect, textContainer: NSTextContainer?) { super.init(frame: frame, textContainer: textContainer) }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        func show(_ look: ChatLook) {
            guard look != self.look else { return }
            self.look = look
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = look.body.extraLeading
            defaultParagraphStyle = paragraph
            font = look.body.nsFont
            textColor = look.ink.nsColor
            insertionPointColor = look.ink.nsColor
            selectedTextAttributes = [.backgroundColor: look.ink.nsColor.withAlphaComponent(0.2)]
            typingAttributes = [.font: look.body.nsFont, .foregroundColor: look.ink.nsColor, .paragraphStyle: paragraph]
            textStorage?.setAttributes(typingAttributes, range: NSRange(location: 0, length: textStorage?.length ?? 0))
        }

        func height(for width: CGFloat) -> CGFloat {
            guard let layoutManager, let textContainer else { return 0 }
            if textContainer.size.width != width { textContainer.size = CGSize(width: width, height: .greatestFiniteMagnitude) }
            layoutManager.ensureLayout(for: textContainer)
            return ceil(layoutManager.usedRect(for: textContainer).height)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: 0, length: 0))
        }

        override func didAddSubview(_ view: NSView) {
            super.didAddSubview(view)
            caretGlide.follow(view, in: self)
        }

        override func didChangeText() {
            hasChanged = true
            super.didChangeText()
        }

        override func setFrameSize(_ size: NSSize) {
            super.setFrameSize(size)
            guard hasChanged else { return }
            hasChanged = false
            scrollRangeToVisible(selectedRange())
        }

        /// Clear of where the card fades out. The original only scrolls a scroll view of the text's own.
        override func scrollRangeToVisible(_ range: NSRange) {
            guard let layoutManager, let textContainer else { return }
            let end = NSRange(location: NSMaxRange(range), length: 0), isLast = end.location >= (textStorage?.length ?? 0)
            var line = layoutManager.extraLineFragmentRect
            if !isLast || line.isEmpty { line = layoutManager.boundingRect(forGlyphRange: layoutManager.glyphRange(forCharacterRange: end, actualCharacterRange: nil), in: textContainer) }
            scrollToVisible(line.insetBy(dx: 0, dy: -CardFade.height))
        }

        // The card scrolls, not this.
        override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
    }
}
