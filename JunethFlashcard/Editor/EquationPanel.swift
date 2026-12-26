import SwiftUI

/// Where the LaTeX of an equation inside a line is written, beside the equation. That's redrawn in its line with every
/// key. Takes up the whole window, to place the panel anywhere in it.
struct EquationPanel: View {
    let equation: OpenEquation
    let editor: PageEditor
    let palette: StudyPalette
    let window: CGSize

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Kept while it's open, so it doesn't jump over the line as that grows.
    @State private var isAbove: Bool

    private static let width: CGFloat = 320
    private static let height: CGFloat = 46
    private static let gap: CGFloat = 6
    private static let margin: CGFloat = 12

    init(equation: OpenEquation, editor: PageEditor, palette: StudyPalette, window: CGSize) {
        self.equation = equation
        self.editor = editor
        self.palette = palette
        self.window = window
        _isAbove = State(initialValue: Self.place(equation, editor).maxY + Self.gap + Self.height + Self.margin > window.height)
    }

    /// The equation, in global coordinates.
    private static func place(_ equation: OpenEquation, _ editor: PageEditor) -> CGRect {
        let block = editor.frames[equation.block] ?? .zero
        return equation.anchor.offsetBy(dx: block.minX, dy: block.minY)
    }

    var body: some View {
        let place = Self.place(equation, editor)
        // From the start of the equation, so that the field stays still as what's written in it grows.
        let left = max(Self.margin, min(place.minX - 18, window.width - Self.width - Self.margin))
        let edge = isAbove ? place.minY - Self.gap : place.maxY + Self.gap
        HStack(spacing: Spacing.sm) {
            LatexField(latex: equation.latex, ink: palette.card.font, write: editor.write) { editor.closeEquation(isBefore: $0) }
                .background(alignment: .leading) {
                    if equation.latex.isEmpty {
                        Text("LaTeX").font(Font(LatexField.font)).foregroundStyle(palette.card.muted.opacity(0.7)).accessibilityHidden(true)
                    }
                }
            LatexWarning(latex: equation.latex, color: palette.card.muted)
        }
        .padding(.horizontal, 14)
        .frame(height: Self.height - 2 * SlashMenuView.rim)
        .menuGlass(palette, width: Self.width, height: Self.height)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            // It still reports while it fades out.
            if editor.equation != nil { editor.equationFrame = frame }
        }
        .onClickOutside(ignoring: []) { editor.closeEquation() }
        .transition(SlashMenuView.transition(from: CGPoint(x: left + Self.width / 2, y: edge), in: window, isPlain: reduceMotion))
        .padding(.leading, left)
        .padding(.top, isAbove ? 0 : edge)
        .padding(.bottom, isAbove ? window.height - edge : 0)
        .frame(width: window.width, height: window.height, alignment: isAbove ? .bottomLeading : .topLeading)
        .animation(PageEditor.spring, value: place)
    }
}

/// Shows that LaTeX can't be drawn as it is, and says why under the pointer.
struct LatexWarning: View {
    let latex: String
    let color: Color

    var body: some View {
        if let problem = Latex.problem(in: latex) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(color)
                .help(problem)
                .accessibilityLabel(problem)
        }
    }
}

/// A line of LaTeX that takes the keyboard as it comes on screen. Leaving it at either end goes on in the text there.
private struct LatexField: NSViewRepresentable {
    let latex: String
    let ink: RGB
    let write: (String) -> Void
    /// Takes whether the caret goes before the equation.
    let close: (Bool) -> Void

    static let font = TextStyle(face: .mono, size: 14, weight: .regular, lineHeight: 22).nsFont

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.font = Self.font
        field.textColor = ink.nsColor
        field.cell?.setAccessibilityLabel("LaTeX of the equation")
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.stringValue = latex
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != latex { field.stringValue = latex }
    }

    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window.makeFirstResponder(self), let editor = currentEditor() as? NSTextView else { return }
            editor.isAutomaticQuoteSubstitutionEnabled = false
            editor.isAutomaticDashSubstitutionEnabled = false
            editor.isAutomaticTextReplacementEnabled = false
            editor.isAutomaticSpellingCorrectionEnabled = false
            editor.isContinuousSpellCheckingEnabled = false
            editor.insertionPointColor = textColor ?? .textColor
            editor.selectedRange = NSRange(location: editor.string.utf16.count, length: 0)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: LatexField

        init(_ parent: LatexField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.write(field.stringValue)
        }

        /// The keyboard has gone elsewhere.
        func controlTextDidEndEditing(_ notification: Notification) { parent.close(false) }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let caret = textView.selectedRange(), end = textView.string.utf16.count
            switch selector {
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)), #selector(NSResponder.cancelOperation(_:)):
                parent.close(false)
            case #selector(NSResponder.moveRight(_:)) where caret == NSRange(location: end, length: 0):
                parent.close(false)
            case #selector(NSResponder.moveLeft(_:)) where caret == NSRange(location: 0, length: 0),
                 #selector(NSResponder.insertBacktab(_:)):
                parent.close(true)
            case #selector(NSResponder.deleteBackward(_:)) where end == 0:
                parent.close(false)
            default:
                return false
            }
            return true
        }
    }
}
