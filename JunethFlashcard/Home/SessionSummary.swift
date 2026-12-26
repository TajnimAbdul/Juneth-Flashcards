import SwiftUI

/// Shown once today's review is done, or when nothing is due. Clicking it throws confetti.
struct SessionSummary: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confetti = Confetti()

    private static let size = CGSize(width: 660, height: 268)
    /// See-through, so the glass shows in the circles and the paintings still locked.
    private static let inset = Color.ink.opacity(0.06)
    private static let edge = Color.ink.opacity(0.12)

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
                // Clear, so the confetti bends through it. The glass brings its own edge and shadow.
                .lightsUp(in: .rect(cornerRadius: Radius.card))
                .glassEffect(.clear.interactive(), in: .rect(cornerRadius: Radius.card))
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityHint("Celebrates with confetti")
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    /// Decks with a card in today's review, best known first. All of them on a day with nothing to review.
    private var decks: [Deck] {
        let today = Set(store.todaysCards.map(\.id))
        return store.decks
            .filter { today.isEmpty ? !$0.cards.isEmpty : $0.cards.contains { today.contains($0.id) } }
            .sorted { $0.progress > $1.progress }
    }

    /// The paintings the learner picked that have started to show, best known first.
    private var unlocked: [Artwork] {
        var seen: Set<Artwork> = []
        return decks.filter { $0.progress > 0 }.compactMap(\.painting).filter { seen.insert($0).inserted }
    }

    private var gallery: some View {
        Grid(horizontalSpacing: Spacing.sm, verticalSpacing: Spacing.sm) {
            let unlocked = unlocked
            ForEach(0..<2) { row in
                GridRow {
                    ForEach(0..<2) { column in
                        let index = row * 2 + column
                        frame(unlocked.indices.contains(index) ? unlocked[index] : nil)
                    }
                }
            }
        }
    }

    /// Stays blank until there's a painting for it.
    private func frame(_ painting: Artwork?) -> some View {
        ZStack {
            Self.inset
            if let painting { PaintingView(painting: painting) }
        }
        .aspectRatio(4 / 3, contentMode: .fit)
        .clipShape(.rect(cornerRadius: Radius.field))
        .overlay(RoundedRectangle(cornerRadius: Radius.field).strokeBorder(Self.edge))
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(counted(unlocked.count, "painting")) unlocked")
                    .textStyle(.mono)
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(Color.inkMuted)
                Text(store.todaysCards.isEmpty ? "All caught up" : "Session wrapped").textStyle(.display).foregroundStyle(Color.ink)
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
                .background(Self.inset, in: .circle)
                .overlay(Circle().strokeBorder(Self.edge))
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
