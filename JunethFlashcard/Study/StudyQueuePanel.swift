import SwiftUI

/// The app's title over the cards still to study, then the cards already reviewed. When studying a deck,
/// a clear glass card at the bottom adds to it. It turns into a red trash while a card from the queue is dragged,
/// or while the one from the stage is held over the queue. Cards in the queue can also be dragged into another order.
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
    let undoRating: (Card.ID) -> Void
    let delete: (Card.ID) -> Void
    let showProperties: (Card.ID) -> Void
    /// The card whose prerequisites are up.
    let infoID: Card.ID?
    let showInfo: (CardInfoPanel.Source) -> Void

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
        /// The furthest the queue can be scrolled.
        var limit: CGFloat = 0
    }

    private static let space = NamedCoordinateSpace.named("queue panel")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                list("Study queue", arrangedQueue) { frame in
                    rows.queue = frame
                    // The queue has scrolled under a pointer that may be holding still.
                    if let drag, drag.isInHand { hold(at: drag.pointer) }
                }

                if !session.reviewed.isEmpty {
                    Rectangle().fill(palette.divider).frame(height: 1)
                    list("Reviewed", session.reviewed) { _ in }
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
                bottom: $0.containerSize.height + $0.contentInsets.top,
                limit: max(0, $0.contentSize.height - $0.containerSize.height)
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
        // Cut short. A drag that ended has already been dropped.
        .onChange(of: isHeld) { if !isHeld { drop(isCancelled: true) } }
        .task(id: scrollSpeed != 0) {
            while scrollSpeed != 0, !Task.isCancelled {
                scroll.scrollTo(y: min(viewport.limit, max(0, viewport.offset + scrollSpeed)))
                try? await Task.sleep(for: .milliseconds(16))
            }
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

    /// In the order it would have if the card being dragged were dropped now.
    private var arrangedQueue: [Card.ID] {
        guard let drag, drag.isInHand else { return session.queue }
        return drag.order
    }

    private var slots: QueueSlots { QueueSlots(frame: rows.queue, count: session.queue.count) }

    private func isTrash(at point: CGPoint) -> Bool { addCard != nil && trashFrame.contains(point) }

    private func move(_ id: Card.ID) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .updating($isHeld) { _, isHeld, _ in isHeld = true }
            .onChanged { value in
                if drag?.isInHand != true { pickUp(id, at: value.startLocation) }
                hold(at: value.location)
            }
            .onEnded { value in
                hold(at: value.location)
                if isTrash(at: value.location) { bin() } else { drop() }
            }
    }

    private func hold(at point: CGPoint) {
        guard var drag, drag.isInHand else { return }
        drag.pointer = point
        drag.corner = CGPoint(x: point.x - drag.grip.width, y: point.y - drag.grip.height)
        self.drag = drag

        let phase = isTrash(at: point) ? RowDrag.Phase.overTrash : .held
        // Away from the queue, the others go back to where they were.
        let isInQueue = phase == .held && slots.isBeside(point)
        let order = isInQueue ? slots.move(drag.card.id, toTop: drag.corner.y, in: session.queue) : session.queue
        guard phase != drag.phase || order != drag.order else { return }
        withAnimation(Motion.queue) {
            self.drag?.phase = phase
            self.drag?.order = order
            self.drag?.scale = phase == .overTrash ? 0.5 : 1.03
        }
    }

    private func pickUp(_ id: Card.ID, at point: CGPoint) {
        guard let frame = rows.frames[id], let card = store.card(id) else { return }
        drag = RowDrag(
            card: card,
            deckTitle: store.deck(containing: id)?.title ?? "",
            size: frame.size,
            grip: CGSize(width: point.x - frame.minX, height: point.y - frame.minY),
            pointer: point,
            corner: frame.origin,
            order: session.queue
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

    /// Settles the card in its new place, or back where it was.
    private func drop(isCancelled: Bool = false) {
        guard let drag, drag.isInHand else { return }
        let order = isCancelled ? session.queue : drag.order
        withAnimation(Motion.queue) {
            if order != session.queue {
                session.arrange(order, moving: drag.card.id)
                // A review draws on every deck, so its order is only for now.
                if session.deckID != nil { store.moveCard(drag.card.id, asIn: order) }
            }
            self.drag?.phase = .returning
            self.drag?.scale = 1
            // A reviewed card isn't in the queue. The list may have been scrolled in the meantime.
            let place = order.firstIndex(of: drag.card.id).map(slots.frame) ?? rows.frames[drag.card.id]
            if let place { self.drag?.corner = place.origin }
        } completion: {
            finish(drag)
        }
    }

    /// Another card may have been picked up since.
    private func finish(_ drag: RowDrag) {
        if self.drag?.id == drag.id { withAnimation(Motion.state) { self.drag = nil } }
    }

    /// How far to scroll the queue each frame, when a card is held near the top or bottom of it.
    private var scrollSpeed: CGFloat {
        guard isHeld, let drag, drag.phase == .held, slots.isBeside(drag.pointer),
              session.queue.contains(drag.card.id) else { return 0 }
        let reach: CGFloat = 40
        let above = TitleBar.height + reach - drag.pointer.y
        let below = drag.pointer.y - (viewport.bottom - reach)
        if below > 0 { return min(1, below / reach) * 10 }
        if above > 0 { return -min(1, above / reach) * 10 }
        return 0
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

    /// A reviewed card can only go in the trash, and a lone card has nowhere to move to.
    private func canDrag(_ id: Card.ID) -> Bool {
        guard risingID == nil else { return false }
        return addCard != nil || (session.queue.count > 1 && session.queue.contains(id))
    }

    /// - Parameter moved: Called with where the rows are, in global coordinates.
    private func list(_ title: String, _ ids: [Card.ID], moved: @escaping (CGRect) -> Void) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text(title).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(counted(ids.count, "card")).monospacedDigit().contentTransition(.numericText())
            }
            .textStyle(.label)
            .foregroundStyle(palette.text.opacity(0.8))

            VStack(spacing: QueueSlots.spacing) {
                ForEach(ids, id: \.self) { id in
                    QueueRow(
                        id: id,
                        isActive: id == session.activeID,
                        palette: palette,
                        undoRating: session.canUndo(id) ? { undoRating(id) } : nil,
                        isInfoOpen: id == infoID,
                        showInfo: { showInfo(.init(id: id, row: rows.frames[id] ?? .zero)) }
                    ) {
                        withAnimation(Motion.flip(reduced: false)) { session.select(id) }
                    }
                    .contextMenu { Button("Properties", systemImage: "info.circle") { showProperties(id) } }
                    .opacity(id == risingID || id == drag?.card.id ? 0 : 1)
                    .highPriorityGesture(move(id), isEnabled: canDrag(id))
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
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { moved($0) }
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
    var pointer: CGPoint
    var corner: CGPoint
    /// What the queue would be if the card were dropped now.
    var order: [Card.ID]
    var phase = Phase.held
    var scale = 1.0
    var opacity = 1.0

    var isInHand: Bool { phase == .held || phase == .overTrash }
}

/// Where each row is, in global coordinates. Not observed, so the panel isn't redrawn as the queue scrolls.
private final class RowFrames {
    /// Around every row in the queue.
    var queue = CGRect.zero
    var frames: [Card.ID: CGRect] = [:]
}

/// The places in the queue, which are all the same height.
nonisolated struct QueueSlots {
    static let spacing = Spacing.sm

    /// Around all of them.
    let frame: CGRect
    let count: Int

    private var pitch: CGFloat { (frame.height + Self.spacing) / CGFloat(max(1, count)) }

    func frame(at index: Int) -> CGRect {
        CGRect(x: frame.minX, y: frame.minY + CGFloat(index) * pitch, width: frame.width, height: pitch - Self.spacing)
    }

    /// Whether a point is in line with the queue, rather than off to its side.
    func isBeside(_ point: CGPoint) -> Bool { (frame.minX - Spacing.panel...frame.maxX + Spacing.panel).contains(point.x) }

    /// Moves a card to the place nearest to where its top is held. One that isn't in the queue changes nothing.
    func move(_ id: Card.ID, toTop top: CGFloat, in queue: [Card.ID]) -> [Card.ID] {
        guard let index = queue.firstIndex(of: id), pitch > 0 else { return queue }
        let place = min(queue.count - 1, max(0, Int(((top - frame.minY) / pitch).rounded())))
        var queue = queue
        queue.insert(queue.remove(at: index), at: place)
        return queue
    }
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
    /// Offered under the pointer on a card that's been rated in this session, whether it's done or coming back.
    let undoRating: (() -> Void)?
    /// Whether its prerequisites are up, which keeps the button there.
    let isInfoOpen: Bool
    let showInfo: () -> Void
    let select: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: select) {
            QueueRowLabel(id: id, palette: palette, buttons: isUndoShown ? .both : isInfoShown ? .info : .none)
                .lightsUp(in: .rect(cornerRadius: Radius.tile), palette.hoverLight)
                .background(palette.row(isActive: isActive), in: .rect(cornerRadius: Radius.tile))
                .overlay(RoundedRectangle(cornerRadius: Radius.tile).strokeBorder(palette.rowBorder(isActive: isActive)))
                .shadow(color: .black.opacity(isActive ? 0.06 : 0), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        // Beside the row's own button, as one inside another can't be clicked.
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 6) {
                if isUndoShown, let undoRating {
                    Button(action: undoRating) {
                        Label("Undo rating", systemImage: "arrow.uturn.backward")
                            .textStyle(.labelSmall)
                            .foregroundStyle(palette.text)
                            .padding(.horizontal, 10)
                            .frame(height: Self.buttonHeight)
                            .lightsUp(in: .capsule, palette.hoverLight)
                            .background(palette.fontButton(isActive: true), in: .capsule)
                            .overlay(Capsule().strokeBorder(palette.rowBorder(isActive: true)))
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity)
                }
                if isInfoShown {
                    Button(action: showInfo) {
                        Image(systemName: "info")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(palette.text)
                            .frame(width: Self.buttonHeight, height: Self.buttonHeight)
                            .lightsUp(in: .circle, palette.hoverLight)
                            .background(palette.fontButton(isActive: true), in: .circle)
                            .overlay(Circle().strokeBorder(palette.rowBorder(isActive: true)))
                    }
                    .buttonStyle(.plain)
                    .help("What to know before this card")
                    .accessibilityLabel(isInfoOpen ? "Hide prerequisites" : "Show prerequisites")
                    .transition(.opacity)
                }
            }
            .padding(CardInfoPanel.Source.buttonInset)
        }
        .onHover { hovering in withAnimation(Motion.state) { isHovered = hovering } }
        .accessibilityActions {
            if let undoRating { Button("Undo rating", action: undoRating) }
            Button("Show prerequisites", action: showInfo)
        }
    }

    private static let buttonHeight = CardInfoPanel.Source.buttonSize
    private var isUndoShown: Bool { isHovered && undoRating != nil }
    private var isInfoShown: Bool { isHovered || isInfoOpen }
}

/// What's in a row's bottom corner, where the percentage is.
private enum RowButtons {
    case none, info, both

    /// How much room they take from the edge of the text.
    var width: CGFloat {
        switch self {
        case .none: 0
        case .info: CardInfoPanel.Source.buttonSize + Spacing.sm
        case .both: 150
        }
    }
}

private struct QueueRowLabel: View {
    let id: Card.ID
    let palette: StudyPalette
    var buttons = RowButtons.none

    @Environment(LibraryStore.self) private var store

    var body: some View {
        if let card = store.card(id) {
            QueueRowText(card: card, deckTitle: store.deck(containing: id)?.title ?? "", palette: palette, buttons: buttons)
        }
    }
}

/// The settings have rows like it too.
struct QueueRowText: View {
    let card: Card
    let deckTitle: String
    let palette: StudyPalette
    fileprivate var buttons = RowButtons.none
    /// In place of the card's own.
    var progress: Double?

    fileprivate init(card: Card, deckTitle: String, palette: StudyPalette, buttons: RowButtons) {
        (self.card, self.deckTitle, self.palette, self.buttons) = (card, deckTitle, palette, buttons)
    }

    init(card: Card, deckTitle: String, palette: StudyPalette, progress: Double? = nil) {
        (self.card, self.deckTitle, self.palette, self.progress) = (card, deckTitle, palette, progress)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.sm) {
                CardTitle(card: card, style: .title).foregroundStyle(palette.text)
                Spacer(minLength: 0)
                if card.isNew { NewTag(palette: palette.card) }
            }
            HStack {
                Text(deckTitle).textStyle(.bodySmall)
                Spacer()
                Text((progress ?? card.mastery.progress).percentText)
                    .textStyle(.mono)
                    // It moves aside for one button, and there's no room for it beside two.
                    .opacity(buttons == .both ? 0 : 1)
                    .frame(width: buttons == .both ? 0 : nil)
                    .fixedSize()
                    .padding(.trailing, buttons.width)
            }
            .foregroundStyle(palette.muted)
        }
        .lineLimit(1)
        .padding(Spacing.md)
    }
}
