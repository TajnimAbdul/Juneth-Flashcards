import SwiftUI

/// A hex value that applies as soon as it's valid, and snaps back if left invalid.
struct HexField: View {
    let label: String
    let card: Card.ID
    @Binding var color: RGB
    let palette: StudyPalette

    static let width: CGFloat = 80

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("\(label) hex value", text: $text)
            .textFieldStyle(.plain)
            .labelsHidden()
            .font(Font(TextStyle.monoField.nsFont))
            .foregroundStyle(palette.text)
            .multilineTextAlignment(.center)
            .focused($isFocused)
            .frame(width: Self.width, height: 32)
            .background(palette.field, in: .rect(cornerRadius: Radius.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.field).strokeBorder(isFocused ? palette.text : palette.fieldBorder))
            .onAppear { text = color.hex }
            // Half-typed text doesn't carry over to a new card.
            .onChange(of: card) { text = color.hex; isFocused = false }
            .onChange(of: text) { _, value in
                // Three digits could be the start of six, so wait for return.
                if isFocused, value.filter(\.isHexDigit).count == 6, let parsed = RGB(hex: value) { color = parsed }
            }
            // A colour picked elsewhere replaces the text, even while the field has the keyboard.
            .onChange(of: color) { _, value in
                if RGB(hex: text)?.hex != value.hex { text = value.hex }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused { commit() }
            }
            .onSubmit(commit)
            // Closing the panel counts as leaving the field.
            .onDisappear(perform: commit)
    }

    private func commit() {
        // Six digits were applied as they were typed.
        if text.filter(\.isHexDigit).count == 3, let parsed = RGB(hex: text) { color = parsed }
        text = (RGB(hex: text) ?? color).hex
    }
}
