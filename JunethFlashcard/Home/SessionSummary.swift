import SwiftUI

/// Shown once today's review is done. Clicking it throws confetti.
struct SessionSummary: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confetti = Confetti()

    private static let size = CGSize(width: 660, height: 268)

    var body: some View {
        // Side by side rather than as a background, which would stretch the
        // button's accessibility frame over the whole window.
        ZStack {
            ConfettiView(confetti: confetti)
            Button {
                if !reduceMotion { confetti.burst(from: Self.size) }
            } label: {
                HStack(spacing: Spacing.lg) {
                    gallery.frame(width: 240)
                    facts
                }
                .padding(Spacing.lg)
                .frame(width: Self.size.width, height: Self.size.height)
                .lightsUp(in: .rect(cornerRadius: Radius.card))
                .background(Color.surfaceCard, in: .rect(cornerRadius: Radius.card))
                .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.hairline))
                .floatingShadow(dark: colorScheme == .dark)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityHint("Celebrates with confetti")
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    /// Decks with a card in today's review, best known first.
    private var decks: [Deck] {
        let today = Set(store.todaysCards.map(\.id))
        return store.decks
            .filter { $0.cards.contains { today.contains($0.id) } }
            .sorted { $0.progress > $1.progress }
    }

    private var unlocked: Set<Painting> { Set(decks.filter { $0.progress > 0 }.map(\.painting)) }

    private var gallery: some View {
        Grid(horizontalSpacing: Spacing.sm, verticalSpacing: Spacing.sm) {
            let slots = slots
            GridRow { frame(slots[0]); frame(slots[1]) }
            GridRow { frame(slots[2]); frame(slots[3]) }
        }
    }

    /// The bundled paintings in their usual places. Artworks the learner picked fill those still locked.
    private var slots: [Painting] {
        var artworks = unlocked.filter { $0.artwork != nil }.sorted { ($0.artwork?.id ?? 0) < ($1.artwork?.id ?? 0) }[...]
        return BundledPainting.allCases.map { painting in
            unlocked.contains(.bundled(painting)) ? .bundled(painting) : artworks.popFirst() ?? .bundled(painting)
        }
    }

    /// Paintings that haven't started to show yet stay blank.
    private func frame(_ painting: Painting) -> some View {
        PaintingView(painting: painting)
            .opacity(unlocked.contains(painting) ? 1 : 0)
            .background(Color.surfaceLow)
            .aspectRatio(4 / 3, contentMode: .fit)
            .clipShape(.rect(cornerRadius: Radius.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.field).strokeBorder(Color.hairline.opacity(0.7)))
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(counted(unlocked.count, "painting")) unlocked")
                    .textStyle(.mono)
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(Color.inkMuted)
                Text("Session wrapped").textStyle(.display).foregroundStyle(Color.ink)
            }
            Grid(alignment: .leading, horizontalSpacing: Spacing.md, verticalSpacing: Spacing.sm) {
                GridRow {
                    fact("Strongest", decks.first?.title ?? "None yet", symbol: "crown")
                    fact("Study time", studyTime, symbol: "clock")
                }
                GridRow {
                    fact("Weakest", decks.last?.title ?? "None yet", symbol: "questionmark")
                    fact("Streak", counted(store.streak, "day"), symbol: "flame")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var studyTime: String {
        let seconds = Int(store.studySecondsToday)
        return seconds >= 3600 ? "\(seconds / 3600)h \(seconds / 60 % 60)m" : "\(seconds / 60)m \(seconds % 60)s"
    }

    private func fact(_ label: String, _ value: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(Color.inkMuted)
                .frame(width: 32, height: 32)
                .background(Color.surfaceLow.opacity(0.7), in: .circle)
                .overlay(Circle().strokeBorder(Color.hairline))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).textStyle(.monoTiny).textCase(.uppercase).tracking(0.5).foregroundStyle(Color.inkMuted)
                Text(value).textStyle(.label).foregroundStyle(Color.ink)
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct PressScaleStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.985 : 1)
                .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
        }
    }
}
