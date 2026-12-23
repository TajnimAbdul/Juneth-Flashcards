import SwiftUI

/// The card on the stage: question on the front, answer on the back.
struct Flashcard: View {
    let card: Card
    let deck: Deck
    let isFlipped: Bool
    /// The copy being typed into, while the learner edits the side that's showing.
    var draft: Binding<Card>?
    var finishEditing: () -> Void = {}
    var showQuestion: () -> Void = {}

    @Environment(\.colorScheme) private var colorScheme
    @State private var codeWidth: CGFloat = 0

    var body: some View {
        FlipCard(isFlipped: isFlipped) {
            side("Question", trailing: EmptyView(), isEditing: draft != nil && !isFlipped) { question(isFlipped ? nil : draft) }
        } back: {
            side("Answer", trailing: backToQuestion, isEditing: draft != nil && isFlipped) { answer(isFlipped ? draft : nil) }
        }
    }

    private var palette: CardPalette { CardPalette(deck.style, colorScheme) }
    private var face: Typeface { deck.style.typeface ?? .cardDefault }

    private func side(
        _ label: String,
        trailing: some View,
        isEditing: Bool,
        @ViewBuilder content: () -> some View
    ) -> some View {
        // Switching cards fades from one view to the next, which the GPU does. Left alone, SwiftUI would
        // blend the old and new text on the CPU for every frame.
        ZStack {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                HStack(spacing: Spacing.sm) {
                    DeckBadge(title: deck.title, palette: palette, face: face)
                    Text(label).textStyle(.mono.face(face)).foregroundStyle(palette.muted)
                    Spacer(minLength: 0)
                    trailing
                }
                Group {
                    if isEditing {
                        // Always scrolls, as changing views midway would lose the caret.
                        ScrollView { content() }
                            .scrollBounceBehavior(.basedOnSize)
                            .transition(.identity)
                    } else {
                        // Scrolls only when the text is taller than the stage.
                        ViewThatFits(in: .vertical) {
                            content()
                            ScrollView { content() }
                        }
                        .transition(.identity)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .id(card.id)
            .transition(.opacity)
        }
        .contentTransition(.identity)
        .padding(Spacing.card)
        // A taller card's text keeps its height while it fades, so it would hang out of a card that's shrinking.
        .clipShape(.rect(cornerRadius: Radius.card))
        .background(palette.background, in: .rect(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(palette.border))
        .floatingShadow(dark: colorScheme == .dark)
        .contentShape(.rect(cornerRadius: Radius.card))
    }

    private func question(_ draft: Binding<Card>?) -> some View {
        let card = draft?.wrappedValue ?? card
        return VStack(alignment: .leading, spacing: Spacing.md) {
            EditableText(
                label: "Question", text: card.question, edits: draft?.question,
                style: .headline.face(face), color: palette.ink, prompt: "Question",
                startsWithCaret: true, finish: finishEditing
            )
            .accessibilityAddTraits(draft == nil ? .isHeader : [])
            if let code = card.code {
                inset {
                    ScrollView(.horizontal) {
                        EditableText(
                            label: "Code", text: code, edits: draft?.code.orEmpty,
                            style: .code, color: palette.ink, prompt: "Code",
                            isCode: true, finish: finishEditing
                        )
                        // A click past the end of a line still lands in the code.
                        .frame(minWidth: codeWidth, alignment: .leading)
                    }
                    .scrollIndicators(.never)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self, of: \.size.width) { codeWidth = $0 }
                }
            }
            if let hint = card.hint {
                EditableText(
                    label: "Hint", text: hint, edits: draft?.hint.orEmpty,
                    style: .body.face(face), color: palette.muted, prompt: "Hint", finish: finishEditing
                )
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func answer(_ draft: Binding<Card>?) -> some View {
        let card = draft?.wrappedValue ?? card
        let isUnwritten = card.answer.isEmpty && draft == nil
        return VStack(alignment: .leading, spacing: Spacing.md) {
            // Short answers read as a headline. Longer ones are set as body text.
            EditableText(
                label: "Answer", text: isUnwritten ? "No answer written yet" : card.answer, edits: draft?.answer,
                style: (card.answer.count <= 80 ? TextStyle.answer : .bodyLarge).face(face),
                color: isUnwritten ? palette.muted : palette.ink, prompt: "Answer",
                startsWithCaret: true, finish: finishEditing
            )
            if let detail = card.detail {
                EditableText(
                    label: "Detail", text: detail, edits: draft?.detail.orEmpty,
                    style: .bodyLarge.face(face), color: palette.ink, prompt: "Detail", finish: finishEditing
                )
            }
            if let note = card.note {
                inset {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                        Image(systemName: "lightbulb")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.muted)
                            .accessibilityHidden(true)
                        EditableText(
                            label: "Note", text: note, edits: draft?.note.orEmpty,
                            style: .bodySmall.face(face), color: palette.ink, prompt: "Note", finish: finishEditing
                        )
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inset(@ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.inset, in: .rect(cornerRadius: Radius.tile))
            .overlay(RoundedRectangle(cornerRadius: Radius.tile).strokeBorder(palette.border))
    }

    private var backToQuestion: some View {
        Button(action: showQuestion) {
            Text("Back to question")
                .textStyle(.label.face(face))
                .foregroundStyle(palette.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .lightsUp(in: .capsule, palette.hoverLight)
                // The light reaches past the text, which stays in line with the card's edge.
                .padding(.horizontal, -10)
                .padding(.vertical, -6)
        }
        .buttonStyle(.plain)
    }
}

private extension Binding where Value == String? {
    var orEmpty: Binding<String> { Binding<String> { wrappedValue ?? "" } set: { wrappedValue = $0 } }
}

/// Shown when every card in the session is done.
struct QueueCompleteCard: View {
    let restart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            MessageBadge(title: "Queue complete", symbol: "checkmark.circle")
            Text("All cards in this study queue are reviewed").textStyle(.headline).foregroundStyle(Color.ink)
            Text("Select any card from the Reviewed list on the left to revisit it, or restart the study queue.")
                .textStyle(.body)
                .foregroundStyle(Color.inkMuted)
            Button(action: restart) {
                Label("Restart study queue", systemImage: "arrow.counterclockwise")
                    .textStyle(.label)
                    .foregroundStyle(Color.onInk)
                    .padding(.horizontal, Spacing.lg)
                    .frame(height: 36)
                    .lightsUp(in: .capsule, .onInk.opacity(0.16))
                    .background(Color.ink, in: .capsule)
            }
            .buttonStyle(.plain)
            .padding(.top, Spacing.xs)
        }
        .modifier(MessageCard())
    }
}

/// Takes the card's place in a deck that has none.
struct EmptyDeckCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            MessageBadge(title: "Empty deck", symbol: "rectangle.on.rectangle.slash")
            Text("This deck has no cards yet").textStyle(.headline).foregroundStyle(Color.ink)
            Text("Click the + in the bottom left corner to write the first one.")
                .textStyle(.body)
                .foregroundStyle(Color.inkMuted)
        }
        .modifier(MessageCard())
    }
}

private struct MessageBadge: View {
    let title: String
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .textStyle(.labelSmall)
            .foregroundStyle(Color.inkMuted)
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.xs)
            .background(Color.surfaceLow, in: .capsule)
    }
}

private struct MessageCard: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .padding(Spacing.card)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surfaceCard, in: .rect(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.hairline))
            .floatingShadow(dark: colorScheme == .dark)
    }
}
