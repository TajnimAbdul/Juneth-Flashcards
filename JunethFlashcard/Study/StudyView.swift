import SwiftUI

/// The study workspace: queue on the left, card on the stage, inspector on request.
struct StudyView: View {
    let session: StudySession
    let exit: () -> Void

    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.hasTrafficLights) private var hasTrafficLights
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    @State private var isInspectorShown = false
    /// True while the inspector fades out.
    @State private var isInspectorFading = false
    /// What was last asked for. A click while the inspector is still fading takes effect once it's gone.
    @State private var wantsInspector = false
    /// The inspector's button, in global coordinates.
    @State private var inspectorButton = CGRect.zero
    @State private var isChoosingPainting = false
    @State private var isFocused = false
    @State private var isPointerNearTop = false
    /// True while the panels slide in or out.
    @State private var isRearranging = false
    @State private var progress: Double
    @State private var drag = CGSize.zero
    @State private var isDragging = false
    @State private var cardSize = CGSize.zero
    @State private var thrown: Toss?
    @State private var clock = Date.now
    /// The last card shown. It stays behind the "queue complete" message.
    @State private var stagedID: Card.ID?

    private struct Toss: Identifiable {
        let id = UUID()
        let card: Card
        let deckTitle: String
        let direction: ThrowDirection
        let offset: CGSize
        let size: CGSize
    }

    init(session: StudySession, exit: @escaping () -> Void) {
        self.session = session
        self.exit = exit
        _progress = State(initialValue: 0)
        _stagedID = State(initialValue: session.activeID)
    }

    private static let panelWidth: CGFloat = 288
    private static let cardWidth: CGFloat = 576
    /// The gap between the floating inspector and the edges of the stage.
    private static let inspectorInset: CGFloat = 12
    /// Room above and below the card for the dock.
    private static let cardClearance: CGFloat = 168
    /// Room in the middle of the stage's bottom edge for the dock, which the painting's credit stays clear of.
    private static let dockAllowance: CGFloat = 360
    /// Far enough down to take the credit off the bottom of the window.
    private static let creditDrop: CGFloat = 64
    /// How close to the top of the window the pointer has to be for the exit focus button to show.
    private static let exitFocusReach = TitleBar.height * 2

    var body: some View {
        GeometryReader { window in
            if let id = session.activeID ?? stagedID, let card = store.card(id), let deck = store.deck(containing: id) {
                workspace(card, deck, in: window.size)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            clock = .now
            progress = activeProgress
        }
        .onDisappear(perform: logStudyTime)
        .onChange(of: session.activeID) { _, id in
            if let id { stagedID = id }
        }
        .onChange(of: activeProgress) { _, value in
            withAnimation(Motion.dissolve) { progress = value }
        }
    }

    private var activeProgress: Double {
        (session.activeID ?? stagedID).flatMap(store.card)?.mastery.progress ?? 0
    }

    /// Drawn back to front: the painting, the cards, the frosted glass, then the controls.
    private func workspace(_ card: Card, _ deck: Deck, in window: CGSize) -> some View {
        let palette = StudyPalette(card: CardPalette(card.style, colorScheme))
        let stage = stageFrame(in: window)
        return ZStack(alignment: .topLeading) {
            StudyStage(
                painting: deck.painting,
                blank: palette.blank,
                frost: palette.frost,
                opening: stage,
                openingRadius: isFocused ? 0 : Radius.tile,
                openingBorder: .white.opacity(isFocused ? 0 : colorScheme == .dark ? 0.12 : 0.35),
                progress: progress,
                center: CGPoint(x: stage.midX + drag.width, y: stage.midY + drag.height)
            ) {
                cards(card, deck, in: stage, window: window)
            } silhouettes: {
                silhouettes(card, in: stage, window: window)
            }

            controls(card, deck, palette, stage: stage)
                .contentTransition(.identity)
        }
        .onContinuousHover { phase in
            isPointerNearTop = if case .active(let pointer) = phase { pointer.y < Self.exitFocusReach } else { false }
        }
        .sheet(isPresented: $isChoosingPainting) {
            PaintingPicker { store.setPainting(.artwork($0), forDeck: deck.id) }
        }
    }

    private func stageFrame(in window: CGSize) -> CGRect {
        if isFocused { return CGRect(origin: .zero, size: window) }
        return CGRect(
            x: Self.panelWidth,
            y: TitleBar.height,
            width: max(0, window.width - Self.panelWidth - Spacing.md),
            height: max(0, window.height - TitleBar.height - Spacing.md)
        )
    }

    // MARK: Cards

    @ViewBuilder
    private func cards(_ card: Card, _ deck: Deck, in stage: CGRect, window: CGSize) -> some View {
        Group {
            if session.isComplete {
                QueueCompleteCard(restart: restart).revealOnAppear()
            } else {
                Flashcard(
                    card: card,
                    deckTitle: deck.title,
                    isFlipped: session.isFlipped,
                    showQuestion: { setFlipped(false) }
                )
                .onGeometryChange(for: CGSize.self, of: \.size) { cardSize = $0 }
                .offset(drag)
                .gesture(moveCard(in: stage.size))
                .pointerStyle(isDragging ? .grabActive : .grabIdle)
                .revealOnAppear(session.turn > 0)
                .id(session.turn)
                .transition(.identity)
            }
        }
        .frame(maxWidth: Self.cardWidth, maxHeight: max(200, stage.height - Self.cardClearance))
        .padding(.horizontal, Spacing.xl)
        .frame(width: stage.width, height: stage.height)
        .offset(x: stage.minX, y: stage.minY)

        if let thrown {
            ThrownCard(direction: thrown.direction, distance: window.width) {
                if self.thrown?.id == thrown.id { self.thrown = nil }
            } content: {
                Flashcard(card: thrown.card, deckTitle: thrown.deckTitle, isFlipped: true)
            }
            .id(thrown.id)
            .transition(.identity)
            .frame(width: thrown.size.width, height: thrown.size.height)
            .position(x: stage.midX + thrown.offset.width, y: stage.midY + thrown.offset.height)
        }
    }

    /// Follows the same moves as `cards`.
    @ViewBuilder
    private func silhouettes(_ card: Card, in stage: CGRect, window: CGSize) -> some View {
        if !session.isComplete {
            silhouette(of: card, size: cardSize)
                .offset(drag)
                .id(session.turn)
                .transition(.identity)
                .position(x: stage.midX, y: stage.midY)
        }
        if let thrown {
            ThrownCard(direction: thrown.direction, distance: window.width, onFinish: {}) {
                silhouette(of: thrown.card, size: thrown.size)
            }
            .id(thrown.id)
            .transition(.identity)
            .position(x: stage.midX + thrown.offset.width, y: stage.midY + thrown.offset.height)
        }
    }

    private func silhouette(of card: Card, size: CGSize) -> some View {
        RoundedRectangle(cornerRadius: Radius.card)
            .fill(CardPalette(card.style, colorScheme).background)
            .frame(width: size.width, height: size.height)
    }

    // MARK: Controls

    /// In focus mode the opening grows to fill the window. The queue and top bar travel as far as the edge
    /// beside them, so the gap between them holds until they are off screen. The inspector floats over the
    /// stage. It appears at once, and fades out.
    private func controls(_ card: Card, _ deck: Deck, _ palette: StudyPalette, stage: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            if isFocused {
                exitFocusButton(palette)
                    .updatesAtOnce(with: card.id)
                    // VoiceOver can't bring the pointer to it. Escape works either way.
                    .opacity(isPointerNearTop || isVoiceOverOn ? 1 : 0)
                    .animation(Motion.settle(0.2), value: isPointerNearTop)
                    .padding(.trailing, Spacing.md)
                    .frame(height: TitleBar.height)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    // Waits for the top bar to clear its corner.
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.2)),
                        removal: .opacity.animation(Motion.state)
                    ))
            } else {
                StudyQueuePanel(session: session, palette: palette)
                    .frame(width: Self.panelWidth)
                    .transition(.offset(x: -Self.panelWidth))
                if isInspectorShown {
                    InspectorPanel(card: card, deck: deck, palette: palette, isFading: isInspectorFading) { isChoosingPainting = true }
                        .updatesAtOnce(with: card.id)
                        .onClickOutside(ignoring: inspectorButton) { showInspector(false) }
                        .padding(Self.inspectorInset)
                        .frame(width: stage.width, height: stage.height, alignment: .topTrailing)
                        .offset(x: stage.minX, y: stage.minY)
                        .transition(.opacity)
                }
                topBar(card, deck, palette)
                    .updatesAtOnce(with: card.id)
                    .transition(.offset(y: -TitleBar.height))
            }

            if !isFocused {
                ZStack {
                    // Nothing to credit until some of the painting shows.
                    if let artwork = deck.painting.artwork, card.mastery.progress > 0 {
                        credit(artwork, palette)
                            .frame(maxWidth: max(120, (stage.width - Self.dockAllowance) / 2), alignment: .leading)
                            .padding(Spacing.md)
                    }
                }
                .frame(width: stage.width, height: stage.height, alignment: .bottomLeading)
                .offset(x: stage.minX, y: stage.minY)
                .transition(.offset(y: Self.creditDrop))
            }

            if !session.isComplete {
                dock(card.style.typeface ?? .cardDefault, palette)
                    .updatesAtOnce(with: card.id)
                    .padding(.bottom, 20)
                    .frame(width: stage.width, height: stage.height, alignment: .bottom)
                    .offset(x: stage.minX, y: stage.minY)
            }
        }
    }

    private func topBar(_ card: Card, _ deck: Deck, _ palette: StudyPalette) -> some View {
        HStack(spacing: Spacing.sm) {
            Button(action: exit) { AppTitle(hoverLight: palette.hoverLight) }
                .help("Back to all decks")
                .padding(.leading, hasTrafficLights ? TitleBar.contentInset : Spacing.panel)
                .frame(width: Self.panelWidth - Spacing.sm, alignment: .leading)

            Button(action: exit) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .glassCircle(TitleBar.controlHeight, tint: palette.control, hoverLight: palette.hoverLight)
            }
            .help("Back to all decks")
            .accessibilityLabel("Back to all decks")

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(card.title).font(Font(TextStyle.title.nsFont))
                // A card without a name goes by its question, which is cut short before the deck's name is.
                Text(" • \(deck.title)").font(Font(TextStyle.body.nsFont)).opacity(0.85).layoutPriority(1)
            }
            .lineLimit(1)
            .padding(.horizontal, Spacing.md)
            .frame(height: TitleBar.controlHeight)
            .glassEffect(.regular.tint(palette.control), in: .capsule)

            Spacer(minLength: Spacing.md)

            viewControls(palette)
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.text)
        .padding(.trailing, Spacing.panel)
        .frame(height: TitleBar.height)
    }

    /// Focus mode and the inspector, side by side in one capsule.
    private func viewControls(_ palette: StudyPalette) -> some View {
        HStack(spacing: 0) {
            Button {
                wantsInspector = false
                rearrange { isFocused = true; isInspectorShown = false }
            } label: {
                viewControlIcon("viewfinder", palette)
            }
            .help("Enter focus mode")
            .accessibilityLabel("Enter focus mode")

            Button { showInspector(!isInspectorShown) } label: {
                viewControlIcon("slider.horizontal.3", palette, isSelected: isInspectorShown)
            }
            .accessibilityAddTraits(isInspectorShown ? .isSelected : [])
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { inspectorButton = $0 }
            .help(isInspectorShown ? "Hide inspector" : "Show inspector")
            .accessibilityLabel(isInspectorShown ? "Hide inspector" : "Show inspector")
        }
        .glassEffect(.regular.tint(palette.control).interactive(), in: .capsule)
    }

    private func viewControlIcon(_ symbol: String, _ palette: StudyPalette, isSelected: Bool = false) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .medium))
            .frame(width: 46, height: TitleBar.controlHeight)
            .lightsUp(in: .capsule, palette.hoverLight, inset: 3)
            .background {
                if isSelected { Capsule().fill(palette.controlSelected).padding(3) }
            }
            .contentShape(.rect)
    }

    private func exitFocusButton(_ palette: StudyPalette) -> some View {
        Button { rearrange { isFocused = false } } label: {
            Label("Exit focus", systemImage: "arrow.down.right.and.arrow.up.left")
                .textStyle(.labelSmall)
                .foregroundStyle(palette.text)
                .padding(.horizontal, Spacing.md)
                .frame(height: 30)
                .glassCapsule(tint: palette.control, hoverLight: palette.hoverLight)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
    }

    private func credit(_ artwork: Artwork, _ palette: StudyPalette) -> some View {
        HStack(spacing: 0) {
            Text(artwork.title)
            // A long title is cut short before the artist's name is.
            Text(" — \(artwork.artist)").layoutPriority(1)
        }
        .textStyle(.labelSmall)
        .lineLimit(1)
        .foregroundStyle(palette.text)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassEffect(.regular.tint(palette.control), in: .capsule)
        .help(artwork.credit)
    }

    private func dock(_ typeface: Typeface, _ palette: StudyPalette) -> some View {
        HStack(spacing: 2) {
            if session.isFlipped {
                ForEach(Rating.allCases) { rating in
                    if rating != Rating.allCases.first { DockDivider() }
                    Button { rate(rating) } label: { Text(rating.label).textStyle(.label.face(typeface)) }
                }
            } else {
                Button { setFlipped(true) } label: { Text("Show answer").textStyle(.labelLarge.face(typeface)) }
                    .buttonStyle(DockButtonStyle(padding: Spacing.lg, hoverLight: palette.hoverLight))
            }
        }
        .foregroundStyle(palette.text)
        .buttonStyle(DockButtonStyle(hoverLight: palette.hoverLight))
        .padding(6)
        .glassEffect(.regular.tint(palette.control), in: .capsule)
        .animation(Motion.settle(0.32), value: session.isFlipped)
        .background {
            // Space turns the card over in either direction.
            Button("Flip card") { setFlipped(!session.isFlipped) }
                .keyboardShortcut(.space, modifiers: [])
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    /// The painting follows the card as it's dragged, then both spring back.
    private func moveCard(in stage: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { value in
                isDragging = true
                let limit = CGSize(width: max(120, stage.width * 0.45), height: max(120, stage.height * 0.45))
                drag = CGSize(
                    width: min(limit.width, max(-limit.width, value.translation.width)),
                    height: min(limit.height, max(-limit.height, value.translation.height))
                )
            }
            .onEnded { _ in
                isDragging = false
                withAnimation(reduceMotion ? .easeOut(duration: 0.18) : .interpolatingSpring(stiffness: 260, damping: 14)) {
                    drag = .zero
                }
            }
    }

    // MARK: Actions

    /// Slides the panels to a new layout. Ignored until the last slide has finished: reversing one midway
    /// adds a second set of panels while the first is still leaving.
    private func rearrange(_ change: () -> Void) {
        guard !isRearranging else { return }
        isRearranging = true
        withAnimation(.smooth(duration: 0.35), completionCriteria: .logicallyComplete, change) { isRearranging = false }
    }

    /// Kept apart from `rearrange`, so a click on Focus that closes the inspector also enters focus mode.
    private func showInspector(_ isShown: Bool) {
        wantsInspector = isShown
        guard !isInspectorFading, isShown != isInspectorShown else { return }
        if isShown {
            isInspectorShown = true
            return
        }
        isInspectorFading = true
        withAnimation(Motion.state, completionCriteria: .logicallyComplete) {
            isInspectorShown = false
        } completion: {
            isInspectorFading = false
            showInspector(wantsInspector)
        }
    }

    private func setFlipped(_ isFlipped: Bool) {
        withAnimation(Motion.flip(reduced: reduceMotion)) { session.isFlipped = isFlipped }
    }

    private func rate(_ rating: Rating) {
        guard let id = session.activeID, let card = store.card(id), let deck = store.deck(containing: id) else { return }
        let offset = drag
        let outcome = withAnimation(Motion.queue) { session.rate(rating) }
        drag = .zero
        thrown = Toss(
            card: card,
            deckTitle: deck.title,
            direction: outcome == .requeued ? .left : .right,
            offset: offset,
            size: cardSize
        )
        store.recordReview(of: id, masteryChange: rating.masteryChange, isDoneForToday: outcome == .reviewed)
        logStudyTime()
    }

    private func restart() {
        withAnimation(Motion.queue) { session.restart() }
    }

    /// Adds the time since the last rating. Long gaps are capped, as the learner has likely stepped away.
    private func logStudyTime() {
        store.addStudyTime(min(300, Date.now.timeIntervalSince(clock)))
        clock = .now
    }
}

private extension View {
    /// Shows a new card's details straight away. Animating this much glass along with the card and the
    /// painting drops frames.
    func updatesAtOnce(with card: Card.ID) -> some View {
        transaction(value: card) { $0.animation = nil }
    }
}
