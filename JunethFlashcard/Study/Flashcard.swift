import SwiftUI

/// The card on the stage: question on the front, answer on the back.
struct Flashcard: View {
    let card: Card
    let deck: Deck
    let isFlipped: Bool
    var showQuestion: () -> Void = {}

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        FlipCard(isFlipped: isFlipped) {
            side("Question", trailing: EmptyView()) { question }
        } back: {
            side("Answer", trailing: backToQuestion) { answer }
        }
    }

    private var palette: CardPalette { CardPalette(deck.style, colorScheme) }
    private var face: Typeface { deck.style.typeface ?? .cardDefault }

    private func side(_ label: String, trailing: some View, @ViewBuilder content: () -> some View) -> some View {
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
                // Scrolls only when the text is taller than the stage.
                ViewThatFits(in: .vertical) {
                    content()
                    ScrollView { content() }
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

    private var question: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text(card.question)
                .textStyle(.headline.face(face))
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
            if let code = card.code {
                inset {
                    ScrollView(.horizontal) { Text(code).textStyle(.code).foregroundStyle(palette.ink) }
                        .scrollIndicators(.never)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let hint = card.hint {
                Text(hint).textStyle(.body.face(face)).foregroundStyle(palette.muted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            // Short answers read as a headline. Longer ones are set as body text.
            Text(card.answer.isEmpty ? "No answer written yet" : card.answer)
                .textStyle((card.answer.count <= 80 ? TextStyle.answer : .bodyLarge).face(face))
                .foregroundStyle(card.answer.isEmpty ? palette.muted : palette.ink)
            if let detail = card.detail {
                Text(detail).textStyle(.bodyLarge.face(face)).foregroundStyle(palette.ink)
            }
            if let note = card.note {
                inset {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                        Image(systemName: "lightbulb")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.muted)
                            .accessibilityHidden(true)
                        Text(note).textStyle(.bodySmall.face(face)).foregroundStyle(palette.ink)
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

/// Shown when every card in the session is done.
struct QueueCompleteCard: View {
    let restart: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Label("Queue complete", systemImage: "checkmark.circle")
                .textStyle(.labelSmall)
                .foregroundStyle(Color.inkMuted)
                .padding(.horizontal, Spacing.md)
                .padding(.vertical, Spacing.xs)
                .background(Color.surfaceLow, in: .capsule)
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
        .fixedSize(horizontal: false, vertical: true)
        .padding(Spacing.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surfaceCard, in: .rect(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.hairline))
        .floatingShadow(dark: colorScheme == .dark)
    }
}
