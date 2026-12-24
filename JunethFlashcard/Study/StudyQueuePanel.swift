import SwiftUI

/// The app's title over the cards still to study, then the cards already reviewed. When studying a deck,
/// a clear glass card at the bottom adds to it, and turns into a red trash while a card is dragged, whether
/// from the stage or from the queue.
struct StudyQueuePanel: View {
    let session: StudySession
    let palette: StudyPalette
    let exit: () -> Void
    /// Adds a card to the end of the queue and returns it, or `nil` if there was no need. `nil` hides the button.
    let addCard: (() -> Card.ID?)?
    /// What a card dragged on the stage makes of the add button.
    let trash: TrashState
    /// Where the trash is, in global coordinates.
    @Binding var trashFrame: CGRect
    let delete: (Card.ID) -> Void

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

    /// The card being dragged out of the queue.
    @State private var drag: RowDrag?
    @State private var rows = RowFrames()
    /// Goes back to false when a drag is cut short too, which doesn't count as ending it.
    @GestureState private var isHeld = false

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
        .overlay { draggedRow }
        .onChange(of: isHeld) { if !isHeld { putBack() } }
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
                    AddCardButton(
                        deckTitle: session.deckID.flatMap { store.deck($0) }?.title ?? "deck",
                        palette: palette,
                        trash: shownTrash
                    ) {
                        add(addCard)
                    }
                    .onHover { isAddHovered = $0 }
                    .frame(width: button.width, height: button.height)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { trashFrame = $0 }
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
            .opacity(isAddHovered || risingID != nil || shownTrash != .hidden ? 1 : 0.4)
            .animation(Motion.hover, value: isAddHovered)
            .animation(Motion.hover, value: shownTrash)
        }
    }

    // MARK: Dragging

    /// A copy of the row that follows the pointer. Its own place in the queue is left empty.
    private var draggedRow: some View {
        GeometryReader { panel in
            if let drag {
                let shape = RoundedRectangle(cornerRadius: Radius.tile)
                let origin = panel.frame(in: .global).origin
                QueueRowText(card: drag.card, deckTitle: drag.deckTitle, palette: palette)
                    .frame(width: drag.size.width, height: drag.size.height)
                    // Solid, unlike the row itself, to be read over the painting.
                    .background(palette.card.background, in: shape)
                    .overlay(shape.strokeBorder(palette.rowBorder(isActive: true)))
                    .floatingShadow(strong: false, dark: palette.sheetScheme == .dark)
                    // Shrinks towards the pointer, so it stays in hand.
                    .scaleEffect(drag.scale, anchor: UnitPoint(x: drag.grip.width / drag.size.width, y: drag.grip.height / drag.size.height))
                    .opacity(drag.opacity)
                    .offset(x: drag.corner.x - origin.x, y: drag.corner.y - origin.y)
                    .id(drag.id)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var shownTrash: TrashState {
        guard let drag else { return trash }
        switch drag.phase {
        case .held: return .shown
        case .overTrash, .binned: return .targeted
        case .returning: return .hidden
        }
    }

    private func move(_ id: Card.ID) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .updating($isHeld) { _, isHeld, _ in isHeld = true }
            .onChanged { value in
                if drag?.isInHand != true { pickUp(id, at: value.startLocation) }
                guard let grip = drag?.grip, drag?.isInHand == true else { return }
                drag?.corner = CGPoint(x: value.location.x - grip.width, y: value.location.y - grip.height)
                let phase = trashFrame.contains(value.location) ? RowDrag.Phase.overTrash : .held
                guard phase != drag?.phase else { return }
                withAnimation(Motion.hover) {
                    drag?.phase = phase
                    drag?.scale = phase == .overTrash ? 0.5 : 1.03
                }
            }
            .onEnded { value in
                if trashFrame.contains(value.location) { bin() } else { putBack() }
            }
    }

    private func pickUp(_ id: Card.ID, at point: CGPoint) {
        guard let frame = rows.frames[id], let card = store.card(id) else { return }
        drag = RowDrag(
            card: card,
            deckTitle: store.deck(containing: id)?.title ?? "",
            size: frame.size,
            grip: CGSize(width: point.x - frame.minX, height: point.y - frame.minY),
            corner: frame.origin
        )
        withAnimation(Motion.hover) { drag?.scale = 1.03 }
    }

    /// The card is deleted at once, and the copy carries on into the trash.
    private func bin() {
        guard let drag, drag.isInHand else { return }
        self.drag?.phase = .binned
        withAnimation(Motion.bin(reduced: reduceMotion)) {
            self.drag?.corner = CGPoint(x: trashFrame.midX - drag.grip.width, y: trashFrame.midY - drag.grip.height)
            self.drag?.scale = 0.1
            self.drag?.opacity = 0
        } completion: {
            finish(drag)
        }
        delete(drag.card.id)
    }

    private func putBack() {
        guard let drag, drag.isInHand else { return }
        withAnimation(Motion.queue) {
            self.drag?.phase = .returning
            self.drag?.scale = 1
            // The queue may have been scrolled in the meantime.
            if let place = rows.frames[drag.card.id] { self.drag?.corner = place.origin }
        } completion: {
            finish(drag)
        }
    }

    /// Another card may have been picked up since.
    private func finish(_ drag: RowDrag) {
        if self.drag?.id == drag.id { withAnimation(Motion.state) { self.drag = nil } }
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
                .opacity(id == risingID || id == drag?.card.id ? 0 : 1)
                // Only where there's a trash to drop it on.
                .highPriorityGesture(move(id), isEnabled: addCard != nil && risingID == nil)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rows.frames[id] = $0 }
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

/// A row that's been picked up. In global coordinates.
private struct RowDrag {
    enum Phase { case held, overTrash, returning, binned }

    let id = UUID()
    /// Kept here, as the copy outlasts a card that's deleted.
    let card: Card
    let deckTitle: String
    let size: CGSize
    /// From the row's corner to the pointer.
    let grip: CGSize
    var corner: CGPoint
    var phase = Phase.held
    var scale = 1.0
    var opacity = 1.0

    var isInHand: Bool { phase == .held || phase == .overTrash }
}

/// Where each row is, in global coordinates. Not observed, so the panel isn't redrawn as the queue scrolls.
private final class RowFrames {
    var frames: [Card.ID: CGRect] = [:]
}

/// Whether the add button is standing in as a trash for the card being dragged.
enum TrashState {
    case hidden, shown
    /// The card would be deleted if it were dropped now.
    case targeted
}

/// Clear glass that fills in under the pointer. As a trash, it's red.
private struct AddCardButton: View {
    /// As tall as a card in the queue.
    static let height: CGFloat = 78

    let deckTitle: String
    let palette: StudyPalette
    let trash: TrashState
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.tile)
        let isTrash = trash != .hidden
        Button(action: action) {
            HoverReader { isHovered in
                Image(systemName: isTrash ? "trash" : "plus")
                    .contentTransition(.symbolEffect(.replace))
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(isTrash ? .white : palette.text)
                    .scaleEffect(trash == .targeted ? 1.25 : 1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.row(isActive: true).opacity(isHovered && !isTrash ? 0.7 : 0), in: shape)
                    .contentShape(shape)
                    .glassEffect(.clear.tint(tint).interactive(), in: shape)
                    .animation(Motion.hover, value: isHovered)
            }
        }
        .buttonStyle(.plain)
        .help("Add a card to \(deckTitle)")
        .accessibilityLabel("Add a card to \(deckTitle)")
    }

    private var tint: Color? {
        switch trash {
        case .hidden: nil
        case .shown: .trash.opacity(0.4)
        case .targeted: .trash.opacity(0.7)
        }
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
            QueueRowText(card: card, deckTitle: store.deck(containing: id)?.title ?? "", palette: palette)
        }
    }
}

private struct QueueRowText: View {
    let card: Card
    let deckTitle: String
    let palette: StudyPalette

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(card.title).textStyle(.title).foregroundStyle(palette.text)
            HStack {
                Text(deckTitle).textStyle(.bodySmall)
                Spacer()
                Text(card.mastery.progress.percentText).textStyle(.mono)
            }
            .foregroundStyle(palette.muted)
        }
        .lineLimit(1)
        .padding(Spacing.md)
    }
}
