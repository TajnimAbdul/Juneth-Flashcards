import SwiftUI

/// Cards still to study, then cards already reviewed.
struct StudyQueuePanel: View {
    let session: StudySession
    let deckTitle: String
    let palette: StudyPalette
    let exit: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                Button(action: exit) {
                    HoverReader { isHovered in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(AppInfo.name).font(Font(TextStyle.title.nsFont)).foregroundStyle(palette.text)
                            Text(deckTitle).font(Font(TextStyle.bodySmall.nsFont)).foregroundStyle(palette.muted)
                        }
                        .opacity(isHovered ? 0.8 : 1)
                        .contentShape(.rect)
                    }
                }
                .buttonStyle(.plain)
                .help("Back to all decks")

                list("Study queue", session.queue)

                if !session.reviewed.isEmpty {
                    Rectangle().fill(palette.divider).frame(height: 1)
                    list("Reviewed", session.reviewed)
                }
            }
            .padding(Spacing.panel)
            // Clears the window's close, minimise and zoom buttons.
            .padding(.top, 20)
        }
        .scrollIndicators(.never)
    }

    private func list(_ title: String, _ ids: [Card.ID]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text(title).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(counted(ids.count, "card")).monospacedDigit().contentTransition(.numericText())
            }
            .textStyle(.label)
            .foregroundStyle(palette.text.opacity(0.8))

            ForEach(ids, id: \.self) { id in
                QueueRow(id: id, isActive: id == session.activeID, palette: palette) {
                    withAnimation(Motion.flip(reduced: false)) { session.select(id) }
                }
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: -8)).combined(with: .scale(scale: 0.97)),
                    removal: .identity
                ))
            }
        }
    }
}

private struct QueueRow: View {
    let id: Card.ID
    let isActive: Bool
    let palette: StudyPalette
    let select: () -> Void

    @Environment(LibraryStore.self) private var store

    var body: some View {
        if let card = store.card(id) {
            Button(action: select) {
                HoverReader { isHovered in
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text(card.title).textStyle(.title).foregroundStyle(palette.text)
                        HStack {
                            Text(store.deck(containing: id)?.title ?? "").textStyle(.bodySmall)
                            Spacer()
                            Text(card.mastery.progress.percentText).textStyle(.mono)
                        }
                        .foregroundStyle(palette.muted)
                    }
                    .lineLimit(1)
                    .padding(Spacing.md)
                    .background(palette.row(isActive: isActive, isHovered: isHovered), in: .rect(cornerRadius: Radius.tile))
                    .overlay(RoundedRectangle(cornerRadius: Radius.tile).strokeBorder(palette.rowBorder(isActive: isActive)))
                    .shadow(color: .black.opacity(isActive ? 0.06 : 0), radius: 2, y: 1)
                    .contentShape(.rect(cornerRadius: Radius.tile))
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isActive ? .isSelected : [])
        }
    }
}
