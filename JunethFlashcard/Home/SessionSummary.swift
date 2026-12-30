import SwiftUI

/// Shown once today's review is done, or when nothing is due. Clicking it throws confetti.
struct SessionSummary: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confetti = Confetti()

    private static let pileWidth: CGFloat = 240
    private static let factsWidth: CGFloat = 348
    /// See-through, so the glass shows in the circles.
    private static let inset = Color.ink.opacity(0.06)
    private static let edge = Color.ink.opacity(0.12)

    var body: some View {
        let paintings = encountered, size = Self.size(hasPaintings: !paintings.isEmpty)
        // Side by side rather than as a background, which would stretch the
        // button's accessibility frame over the whole window.
        ZStack {
            ConfettiView(confetti: confetti)
            Button {
                if !reduceMotion { confetti.burst(from: size) }
            } label: {
                HStack(spacing: Spacing.lg) {
                    if !paintings.isEmpty { PaintingPile(paintings: paintings).frame(width: Self.pileWidth) }
                    facts(paintings.count)
                }
                .padding(Spacing.lg)
                .frame(width: size.width, height: size.height)
                // Clear, so the confetti bends through it. The glass brings its own edge and shadow.
                .lightsUp(in: .rect(cornerRadius: Radius.card))
                .glassEffect(.clear.interactive(), in: .rect(cornerRadius: Radius.card))
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityHint("Celebrates with confetti")
        }
        .frame(width: size.width, height: size.height)
    }

    /// Without any paintings, there's only room for the facts.
    private static func size(hasPaintings: Bool) -> CGSize {
        CGSize(width: factsWidth + (hasPaintings ? pileWidth + Spacing.lg : 0) + 2 * Spacing.lg, height: hasPaintings ? 268 : 232)
    }

    /// Decks with a card in today's review, best known first. All of them on a day with nothing to review.
    private var decks: [Deck] {
        let today = Set(store.todaysCards.map(\.id))
        return store.decks
            .filter { today.isEmpty ? !$0.cards.isEmpty : $0.cards.contains { today.contains($0.id) } }
            .sorted { $0.progress > $1.progress }
    }

    /// The paintings the learner has studied in front of, best known first. They're behind the cards from the start,
    /// so it doesn't matter how much is known.
    private var encountered: [Artwork] {
        var seen: Set<Artwork> = []
        return decks.filter { $0.cards.contains { !$0.isNew } }.compactMap(\.painting).filter { seen.insert($0).inserted }
    }

    private func facts(_ paintings: Int) -> some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                if paintings > 0 {
                    Text("\(counted(paintings, "painting")) encountered")
                        .textStyle(.mono)
                        .textCase(.uppercase)
                        .tracking(0.6)
                        .foregroundStyle(Color.inkMuted)
                }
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

/// Up to four paintings, lying on each other like prints on a table. The first is on top. The fewer there are, the
/// larger they are, so the pile always takes up about the same room.
struct PaintingPile: View {
    let paintings: [Artwork]

    private struct Place {
        let x, y: CGFloat
        let angle: Double
    }

    /// For one painting, for two and so on. Made for 240 by 220 points.
    private static let layouts: [(width: CGFloat, places: [Place])] = [
        (212, [Place(x: 0, y: 0, angle: -3)]),
        (166, [Place(x: -28, y: -38, angle: -5), Place(x: 28, y: 38, angle: 5)]),
        (150, [Place(x: -36, y: -44, angle: -6), Place(x: 36, y: -4, angle: 5), Place(x: -18, y: 48, angle: -2)]),
        (134, [Place(x: -44, y: -46, angle: -6), Place(x: 44, y: -34, angle: 5), Place(x: -40, y: 42, angle: 4), Place(x: 42, y: 50, angle: -5)]),
    ]

    var body: some View {
        let shown = Array(paintings.prefix(Self.layouts.count))
        if !shown.isEmpty {
            let (width, places) = Self.layouts[shown.count - 1]
            ZStack {
                ForEach(Array(zip(shown, places).reversed()), id: \.0) { painting, place in
                    Print(painting: painting)
                        .frame(width: width, height: width / Print.aspect)
                        .rotationEffect(.degrees(place.angle))
                        .offset(x: place.x, y: place.y)
                }
            }
            .accessibilityHidden(true)
        }
    }
}

/// One painting in the pile. Its hairline goes with the colour along its edges, as the user asked.
private struct Print: View {
    static let aspect: CGFloat = 4 / 3

    let painting: Artwork

    @State private var hairline: RGB?

    var body: some View {
        PaintingView(painting: painting)
            .clipShape(.rect(cornerRadius: Radius.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.field).strokeBorder(hairline?.color() ?? .hairline))
            .compositingGroup()
            .shadow(color: .ambientShadow.opacity(0.22), radius: 4, y: 2)
            .task(id: painting) {
                let color = await ArtworkImages.shared.backdrop(of: painting)?.hairline(aspect: Self.aspect)
                withAnimation(Motion.state) { hairline = color }
            }
    }
}
