import SwiftUI

/// The title of the card on the stage, alone in its glass beside the way home. A click on it changes the title: it starts out
/// selected, Return or a click elsewhere keeps what's typed, and Escape doesn't.
struct CardNameCapsule: View {
    let card: Card
    let typeface: Typeface
    let palette: StudyPalette
    /// What's being typed. `nil` when nothing is.
    @Binding var naming: Naming?
    let finish: () -> Void

    private static let prompt = "Add a title"
    private static let padding: CGFloat = 14
    /// Room to click and type in, however short the title.
    private static let leastWidth: CGFloat = 120

    var body: some View {
        Group {
            if naming?.id == card.id { field } else { button }
        }
        .frame(height: TitleBar.controlHeight)
        .glassCapsule(tint: palette.control, hoverLight: palette.hoverLight)
        .onClickOutside(ignoring: []) { if naming != nil { finish() } }
    }

    private var button: some View {
        Button { naming = Naming(id: card.id, name: card.name ?? "") } label: {
            label(card.name ?? "")
                .padding(.horizontal, Self.padding)
                .frame(maxHeight: .infinity)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .help(card.name ?? "Give this card a title")
        .accessibilityLabel(card.name.map { "Title, \($0)" } ?? Self.prompt)
        .accessibilityHint(card.name == nil ? "" : "Changes the title")
    }

    /// As wide as what's typed, so the glass grows with it.
    private var field: some View {
        let name = Binding { naming?.name ?? "" } set: { naming?.name = $0 }
        return label(name.wrappedValue)
            .opacity(name.wrappedValue.isEmpty ? 1 : 0)
            .accessibilityHidden(true)
            .frame(minWidth: Self.leastWidth, alignment: .leading)
            .overlay {
                TypingField(
                    text: name, name: "Title", font: style.nsFont, color: palette.text,
                    stop: finish, submit: finish, cancel: { naming = nil }
                )
                // Room for the caret at the end.
                .padding(.trailing, -Self.padding / 2)
            }
            .padding(.horizontal, Self.padding)
    }

    private var style: TextStyle { .labelLarge.face(typeface) }

    private func label(_ name: String) -> some View {
        Text(name.isEmpty ? Self.prompt : name)
            .textStyle(style)
            // The muted colour is too faint on glass over a painting.
            .foregroundStyle(palette.text.opacity(name.isEmpty ? 0.75 : 1))
            .lineLimit(1)
    }
}
