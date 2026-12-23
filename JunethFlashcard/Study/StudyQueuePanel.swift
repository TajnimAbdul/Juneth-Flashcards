import SwiftUI

/// The app's title over the cards still to study, then the cards already reviewed. When studying a deck,
/// a clear glass card at the bottom adds to it.
struct StudyQueuePanel: View {
    let session: StudySession
    let palette: StudyPalette
    let exit: () -> Void
    /// Adds a card to the end of the queue and returns it, or `nil` if there was no need. `nil` hides the button.
    let addCard: (() -> Card.ID?)?

    @Environment(LibraryStore.self) private var store
    @Environment(\.hasTrafficLights) private var hasTrafficLights
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The card on its way from the add button to its place in the queue, which stays empty until it lands.
    @State private var risingID: Card.ID?
    /// How far it has come, from 0 to 1.
    @State private var rise = 0.0
    /// Its place in the queue, in the panel's coordinates.
    @State private var landing: CGRect?

    @State private var isAddHovered = false
    @State private var scroll = ScrollPosition()
    @State private var viewport = Viewport()
    /// Where the queue is scrolled from and to as a new card rises.
    @State private var scrollPath = (from: 0.0, to: 0.0)

    private struct Viewport: Equatable {
        /// How far the queue has been scrolled.
        var offset: CGFloat = 0
        /// Where the queue goes out of sight, in the panel's coordinates.
        var bottom: CGFloat = 0
    }

    private static let space = NamedCoordinateSpace.named("queue panel")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                list("Study queue", session.queue)

                if !session.reviewed.isEmpty {
                    Rectangle().fill(palette.divider).frame(height: 1)
                    list("Reviewed", session.reviewed)
                }
            }
            .padding(.horizontal, Spacing.panel)
            .padding(.top, Spacing.sm)
            .padding(.bottom, Spacing.panel)
        }
        .scrollIndicators(.never)
        .scrollPosition($scroll)
        .onScrollGeometryChange(for: Viewport.self) {
            Viewport(
                offset: $0.contentOffset.y + $0.contentInsets.top,
                bottom: $0.containerSize.height + $0.contentInsets.top
            )
        } action: { viewport = $1 }
        // Frame by frame, as SwiftUI's own scroll animation stops short in a queue that has just grown.
        .modifier(EachFrame(value: rise) { rise in
            guard risingID != nil, scrollPath.from != scrollPath.to else { return }
            scroll.scrollTo(y: scrollPath.from + (scrollPath.to - scrollPath.from) * min(1, rise))
        })
        // Ends above the add button, which is too clear to read against cards passing behind it.
        .mask {
            VStack(spacing: 0) {
                Color.black
                if addCard != nil {
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Spacing.md)
                }
            }
        }
        .padding(.bottom, addCard == nil ? 0 : AddCardButton.height + Spacing.md)
        .topBar {
            Button(action: exit) { AppTitle(hoverLight: palette.hoverLight) }
                .buttonStyle(.plain)
                .foregroundStyle(palette.text)
                .help("Back to all decks")
                .padding(.leading, hasTrafficLights ? TitleBar.contentInset : Spacing.panel)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: landing == nil) { _, isUnknown in
            guard !isUnknown, risingID != nil else { return }
            planScroll()
            withAnimation(Motion.rise(reduced: reduceMotion), completionCriteria: .logicallyComplete) { rise = 1 } completion: {
                withAnimation(Motion.settle(0.2)) { self.risingID = nil }
            }
        }
        .overlay {
            if let addCard { adding(addCard) }
        }
        .coordinateSpace(Self.space)
    }

    /// The add button and the card rising out of it. In one container, their glass pulls apart like a liquid.
    private func adding(_ addCard: @escaping () -> Card.ID?) -> some View {
        GeometryReader { panel in
            let button = CGRect(
                x: Spacing.panel,
                // Level with the bottom of the stage.
                y: panel.size.height - Spacing.md - AddCardButton.height,
                width: panel.size.width - 2 * Spacing.panel,
                height: AddCardButton.height
            )
            GlassEffectContainer(spacing: Spacing.lg) {
                ZStack(alignment: .topLeading) {
                    AddCardButton(deckTitle: session.deckID.flatMap { store.deck($0) }?.title ?? "deck", palette: palette) {
                        add(addCard)
                    }
                    .onHover { isAddHovered = $0 }
                    .frame(width: button.width, height: button.height)
                    .offset(x: button.minX, y: button.minY)

                    if let risingID {
                        QueueRowLabel(id: risingID, palette: palette)
                            .modifier(RisingCard(rise: rise, start: button, end: landing ?? button, palette: palette))
                            .transition(.asymmetric(insertion: .identity, removal: .opacity))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }
            // Nearly clear at rest. Glass in a container ignores any opacity set inside it.
            .opacity(isAddHovered || risingID != nil ? 1 : 0.4)
            .animation(Motion.hover, value: isAddHovered)
        }
    }

    private func add(_ addCard: () -> Card.ID?) {
        guard risingID == nil, let id = addCard() else { return }
        rise = 0
        landing = nil
        risingID = id
    }

    /// Scrolls just far enough to bring the new card's place into view.
    private func planScroll() {
        guard let landing else { return }
        let below = landing.maxY + Spacing.panel - viewport.bottom
        let above = landing.minY - Spacing.sm - TitleBar.height
        scrollPath = (viewport.offset, viewport.offset + (below > 0 ? below : min(0, above)))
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
                .opacity(id == risingID ? 0 : 1)
                .onGeometryChange(for: CGRect?.self) { id == risingID ? $0.frame(in: Self.space) : nil } action: {
                    if let frame = $0 { landing = frame }
                }
                .transition(.asymmetric(
                    insertion: id == risingID
                        ? .identity
                        : .opacity.combined(with: .offset(y: -8)).combined(with: .scale(scale: 0.97)),
                    removal: .identity
                ))
            }
        }
    }
}

/// Clear glass that fills in under the pointer.
private struct AddCardButton: View {
    /// As tall as a card in the queue.
    static let height: CGFloat = 78

    let deckTitle: String
    let palette: StudyPalette
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.tile)
        Button(action: action) {
            HoverReader { isHovered in
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(palette.text)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.row(isActive: true).opacity(isHovered ? 0.7 : 0), in: shape)
                    .contentShape(shape)
                    .glassEffect(.clear.interactive(), in: shape)
                    .animation(Motion.hover, value: isHovered)
            }
        }
        .buttonStyle(.plain)
        .help("Add a card to \(deckTitle)")
        .accessibilityLabel("Add a card to \(deckTitle)")
    }
}

/// Reports each step of an animated value.
private struct EachFrame: ViewModifier, Animatable {
    var value: Double
    let action: (Double) -> Void

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    func body(content: Content) -> some View {
        content.onChange(of: value) { _, value in action(value) }
    }
}

/// Carries a new card from the add button up to its place in the queue, turning from clear glass into a row.
private struct RisingCard: ViewModifier, Animatable {
    var rise: Double
    let start: CGRect
    let end: CGRect
    let palette: StudyPalette

    var animatableData: Double {
        get { rise }
        set { rise = newValue }
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.tile)
        let solidity = min(1, max(0, (rise - 0.2) / 0.6))
        content
            .opacity(solidity)
            .frame(width: end.width, height: end.height)
            .background(palette.row(isActive: true).opacity(solidity), in: shape)
            .overlay(shape.strokeBorder(palette.rowBorder(isActive: true)).opacity(solidity))
            .glassEffect(.clear, in: shape)
            .offset(x: end.minX, y: start.minY + (end.minY - start.minY) * rise)
    }
}

private struct QueueRow: View {
    let id: Card.ID
    let isActive: Bool
    let palette: StudyPalette
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            QueueRowLabel(id: id, palette: palette)
                .lightsUp(in: .rect(cornerRadius: Radius.tile), palette.hoverLight)
                .background(palette.row(isActive: isActive), in: .rect(cornerRadius: Radius.tile))
                .overlay(RoundedRectangle(cornerRadius: Radius.tile).strokeBorder(palette.rowBorder(isActive: isActive)))
                .shadow(color: .black.opacity(isActive ? 0.06 : 0), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

private struct QueueRowLabel: View {
    let id: Card.ID
    let palette: StudyPalette

    @Environment(LibraryStore.self) private var store

    var body: some View {
        if let card = store.card(id) {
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
        }
    }
}
