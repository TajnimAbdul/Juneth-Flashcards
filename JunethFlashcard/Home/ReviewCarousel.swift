import SwiftUI

/// Today's cards on a ring. Drag, use the arrows or dots, or click a side card to turn it.
struct ReviewCarousel: View {
    let cards: [Card]
    /// Unbounded: whole numbers centre a card, and the ring wraps around.
    @Binding var position: Double
    let isEnabled: Bool
    let open: (Card) -> Void

    @State private var dragStart: Double?

    private static let turn = Animation.smooth(duration: 0.5)
    private static let pointsPerCard: CGFloat = 460

    var body: some View {
        VStack(spacing: Spacing.md) {
            HStack(spacing: Spacing.lg) {
                arrow("chevron.left", "Previous due card", key: .leftArrow, by: -1)
                ring
                arrow("chevron.right", "Next due card", key: .rightArrow, by: 1)
            }
            .padding(.vertical, Spacing.sm)
            .contentShape(.rect)
            .gesture(spin)
            .pointerStyle(dragStart == nil ? .grabIdle : .grabActive)

            dots
        }
    }

    private var ring: some View {
        ZStack {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                CarouselCard(card: card)
                    .onTapGesture { tap(card, at: index) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { tap(card, at: index) }
                    .modifier(RingPlacement(position: position, index: index, count: cards.count))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 288)
    }

    private func arrow(_ symbol: String, _ label: String, key: KeyEquivalent, by step: Double) -> some View {
        Button { turn(to: position.rounded() + step) } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.ink)
                .frame(width: 40, height: 40)
                .lightsUp(in: .circle)
                .background(Color.surfaceCard.opacity(0.75), in: .circle)
                .overlay(Circle().strokeBorder(Color.hairline.opacity(0.6)))
                .shadow(color: .black.opacity(0.06), radius: 1.5, y: 1)
        }
        .buttonStyle(.plain)
        .pointerStyle(.default)
        .keyboardShortcut(key, modifiers: [])
        .disabled(!isEnabled || cards.count < 2)
        .accessibilityLabel(label)
    }

    private var dots: some View {
        let active = Self.wrapped(Int(position.rounded()), count: cards.count)
        return HStack(spacing: Spacing.sm) {
            ForEach(cards.indices, id: \.self) { index in
                Button { turn(to: position.rounded() + offset(of: index)) } label: {
                    // Too small for a wash of light to show.
                    HoverReader { isHovered in
                        Capsule()
                            .fill(index == active ? Color.ink : isHovered ? .inkMuted : .hairline)
                            .frame(width: index == active ? 24 : 8, height: 8)
                            .contentShape(.rect)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Card \(index + 1)")
                .accessibilityAddTraits(index == active ? .isSelected : [])
            }
        }
        .animation(Motion.state, value: active)
    }

    private var spin: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                guard cards.count > 1 else { return }
                let start = dragStart ?? position
                dragStart = start
                position = start - value.translation.width / Self.pointsPerCard
            }
            .onEnded { value in
                guard let start = dragStart else { return }
                dragStart = nil
                turn(to: (start - value.predictedEndTranslation.width / Self.pointsPerCard).rounded())
            }
    }

    private func tap(_ card: Card, at index: Int) {
        let distance = offset(of: index)
        if abs(distance) < 0.25 { open(card) } else { turn(to: position.rounded() + distance.rounded()) }
    }

    private func turn(to target: Double) {
        withAnimation(Self.turn) { position = target }
    }

    private func offset(of index: Int) -> Double {
        RingPlacement.distance(from: position, to: index, count: cards.count)
    }

    static func wrapped(_ index: Int, count: Int) -> Int {
        count == 0 ? 0 : ((index % count) + count) % count
    }
}

/// Places a card on the ring: full size at the front, small and turned at the sides, hidden behind.
private struct RingPlacement: ViewModifier, Animatable {
    var position: Double
    let index: Int
    let count: Int

    @Environment(\.colorScheme) private var colorScheme

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    /// The shortest way round from the front to a card, in cards.
    static func distance(from position: Double, to index: Int, count: Int) -> Double {
        let length = Double(count)
        let raw = (Double(index) - position + length / 2).truncatingRemainder(dividingBy: length)
        return (raw < 0 ? raw + length : raw) - length / 2
    }

    func body(content: Content) -> some View {
        let distance = Self.distance(from: position, to: index, count: count)
        let nearness = max(0, 1 - abs(distance))
        let angle = distance * .pi / 2
        // Cards at the sides sit back from the viewer, which shrinks them and pulls them inward.
        let depth = 1400 / (1400 + (1 - cos(angle)) * 165)
        let visibility = abs(distance) <= 1.45 ? 1 : max(0, 1 - (abs(distance) - 1.45) / 0.35)

        content
            .floatingShadow(strong: nearness > 0.5, dark: colorScheme == .dark)
            .rotation3DEffect(.degrees(-sin(angle) * 16), axis: (x: 0, y: 1, z: 0), perspective: 0.2)
            .scaleEffect((0.5 + 0.5 * nearness) * depth)
            .offset(x: sin(angle) * 402 * depth)
            .opacity(visibility * (0.76 + 0.24 * nearness))
            .allowsHitTesting(abs(distance) <= 1.35)
            .accessibilityHidden(abs(distance) > 1.35)
            .zIndex(20 + 20 * cos(angle))
    }
}

private struct CarouselCard: View {
    let card: Card

    private static let width: CGFloat = 496

    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let deck = store.deck(containing: card.id)
        let style = deck?.style ?? CardStyle()
        let palette = CardPalette(style, colorScheme)
        HoverReader { isHovered in
            VStack(alignment: .leading, spacing: Spacing.md) {
                DeckBadge(title: deck?.title ?? "", palette: palette, face: style.typeface)
                Spacer(minLength: 0)
                CardTitle(card: card, style: .display.face(style.typeface), width: Self.width - 2 * Spacing.card, lines: 2)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(palette.ink)
                Spacer(minLength: 0)
                footer(palette, style.typeface)
            }
            .padding(Spacing.card)
            .frame(width: Self.width, height: 276, alignment: .leading)
            .background(palette.background, in: .rect(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(isHovered ? palette.ink : palette.border))
            .contentShape(.rect(cornerRadius: Radius.card))
        }
        .accessibilityElement(children: .combine)
    }

    private func footer(_ palette: CardPalette, _ face: Typeface?) -> some View {
        VStack(spacing: Spacing.md) {
            Rectangle().fill(palette.border).frame(height: 1)
            HStack {
                Text("\(card.mastery.progress.percentText) mastery")
                    .textStyle(.mono.face(face))
                    .foregroundStyle(palette.muted)
                Spacer()
                HStack(spacing: Spacing.xs) {
                    Text("Open card").textStyle(.labelLarge.face(face))
                    Image(systemName: "arrow.right").font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(palette.ink)
            }
        }
    }
}
