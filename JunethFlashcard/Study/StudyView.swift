import SwiftUI

/// The study workspace: queue on the left, card on the stage, inspector on the right.
struct StudyView: View {
    let session: StudySession
    let exit: () -> Void

    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("cardTypeface") private var typeface = Typeface.serif

    @State private var isInspectorShown = true
    @State private var isFocused = false
    @State private var progress: Double
    @State private var drag = CGSize.zero
    @State private var isDragging = false
    @State private var thrown: Toss?
    @State private var clock = Date.now
    /// The last card shown. It stays behind the "queue complete" message.
    @State private var stagedID: Card.ID?

    private struct Toss: Identifiable {
        let id = UUID()
        let card: Card
        let deckTitle: String
        let direction: ThrownCard<Flashcard>.Direction
        let offset: CGSize
    }

    init(session: StudySession, exit: @escaping () -> Void) {
        self.session = session
        self.exit = exit
        _progress = State(initialValue: 0)
        _stagedID = State(initialValue: session.activeID)
    }

    private static let panelWidth: CGFloat = 288
    private static let cardWidth: CGFloat = 576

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

    private func workspace(_ card: Card, _ deck: Deck, in window: CGSize) -> some View {
        let palette = StudyPalette(card: CardPalette(card.style, colorScheme))
        let stage = stageFrame(in: window)
        return ZStack(alignment: .topLeading) {
            DissolveBackdrop(
                painting: deck.painting,
                blank: palette.blank,
                frost: palette.frost,
                stage: stage,
                stageRadius: isFocused ? 0 : Radius.tile,
                progress: progress,
                center: CGPoint(x: stage.midX + drag.width, y: stage.midY + drag.height)
            )

            if !isFocused {
                StudyQueuePanel(session: session, deckTitle: deck.title, palette: palette, exit: exit)
                    .frame(width: Self.panelWidth)
                    .transition(.opacity)
                if isInspectorShown {
                    InspectorPanel(card: card, painting: deck.painting, palette: palette, typeface: $typeface)
                        .frame(width: Self.panelWidth)
                        .offset(x: window.width - Self.panelWidth)
                        .transition(.opacity)
                }
            }

            self.stage(card, deck, palette, size: stage.size)
                .frame(width: stage.width, height: stage.height)
                .overlay {
                    RoundedRectangle(cornerRadius: isFocused ? 0 : Radius.tile)
                        .strokeBorder(.white.opacity(isFocused ? 0 : colorScheme == .dark ? 0.12 : 0.35))
                        .allowsHitTesting(false)
                }
                .offset(x: stage.minX, y: stage.minY)

            if let thrown {
                ThrownCard(direction: thrown.direction, distance: window.width) {
                    if self.thrown?.id == thrown.id { self.thrown = nil }
                } content: {
                    Flashcard(card: thrown.card, deckTitle: thrown.deckTitle, face: typeface, isFlipped: true)
                }
                .id(thrown.id)
                .transition(.identity)
                .frame(width: min(Self.cardWidth, stage.width - Spacing.xl * 2))
                .frame(maxHeight: stage.height - 200)
                .position(x: stage.midX + thrown.offset.width, y: stage.midY + thrown.offset.height)
            }
        }
        .animation(.smooth(duration: 0.35), value: isFocused)
        .animation(.smooth(duration: 0.35), value: isInspectorShown)
    }

    private func stageFrame(in window: CGSize) -> CGRect {
        if isFocused { return CGRect(origin: .zero, size: window) }
        let trailing = isInspectorShown ? Self.panelWidth : Spacing.md
        return CGRect(
            x: Self.panelWidth,
            y: Spacing.md,
            width: max(0, window.width - Self.panelWidth - trailing),
            height: max(0, window.height - Spacing.md * 2)
        )
    }

    // MARK: Stage

    private func stage(_ card: Card, _ deck: Deck, _ palette: StudyPalette, size: CGSize) -> some View {
        ZStack {
            Group {
                if session.isComplete {
                    QueueCompleteCard(restart: restart).revealOnAppear()
                } else {
                    Flashcard(
                        card: card,
                        deckTitle: deck.title,
                        face: typeface,
                        isFlipped: session.isFlipped,
                        showQuestion: { setFlipped(false) }
                    )
                    .offset(drag)
                    .gesture(moveCard(in: size))
                    .pointerStyle(isDragging ? .grabActive : .grabIdle)
                    .revealOnAppear(session.turn > 0)
                    .id(session.turn)
                    .transition(.identity)
                }
            }
            .frame(maxWidth: Self.cardWidth, maxHeight: max(200, size.height - 200))
            .padding(.horizontal, Spacing.xl)

            if isFocused {
                exitFocusButton
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(Spacing.lg)
            } else {
                topBar(card, deck, palette).frame(maxHeight: .infinity, alignment: .top)
            }

            if !session.isComplete {
                dock.frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 20)
            }
        }
    }

    private func topBar(_ card: Card, _ deck: Deck, _ palette: StudyPalette) -> some View {
        HStack(spacing: Spacing.sm) {
            Button(action: exit) {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).glassCircle(36, tint: palette.control)
            }
            .help("Back to all decks")
            .accessibilityLabel("Back to all decks")

            VStack(alignment: .leading, spacing: 0) {
                Text(card.title).font(Font(TextStyle.title.nsFont))
                Text(deck.title).font(Font(TextStyle.bodySmall.nsFont)).opacity(0.85)
            }
            .lineLimit(1)
            .padding(.horizontal, Spacing.md)
            .frame(height: 44)
            .glassEffect(.regular.tint(palette.control), in: .capsule)

            Spacer(minLength: Spacing.md)

            Button { isFocused = true } label: {
                Label("Focus", systemImage: "viewfinder")
                    .textStyle(.label)
                    .padding(.horizontal, Spacing.md)
                    .frame(height: 36)
                    .glassCapsule(tint: palette.control)
            }
            .fixedSize()
            .help("Enter focus mode")

            Button { isInspectorShown.toggle() } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 14, weight: .medium)).glassCircle(36, tint: palette.control)
            }
            .help(isInspectorShown ? "Hide inspector" : "Show inspector")
            .accessibilityLabel(isInspectorShown ? "Hide inspector" : "Show inspector")
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.text)
        .padding(.horizontal, Spacing.lg)
        .padding(.top, Spacing.md)
        .padding(.bottom, Spacing.xl)
        .background {
            LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.10), .clear], startPoint: .top, endPoint: .bottom)
                .clipShape(.rect(topLeadingRadius: Radius.tile, topTrailingRadius: Radius.tile))
                .allowsHitTesting(false)
        }
    }

    private var exitFocusButton: some View {
        Button { isFocused = false } label: {
            Label("Exit focus", systemImage: "arrow.down.right.and.arrow.up.left")
                .textStyle(.labelSmall)
                .foregroundStyle(Color.ink)
                .padding(.horizontal, Spacing.md)
                .frame(height: 30)
                .glassCapsule()
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
    }

    private var dock: some View {
        HStack(spacing: 2) {
            if session.isFlipped {
                ForEach(Rating.allCases) { rating in
                    if rating != Rating.allCases.first { DockDivider() }
                    Button { rate(rating) } label: { Text(rating.label).textStyle(.label.face(typeface)) }
                }
            } else {
                Button { setFlipped(true) } label: { Text("Show answer").textStyle(.labelLarge.face(typeface)) }
                    .buttonStyle(DockButtonStyle(padding: Spacing.lg))
            }
        }
        .foregroundStyle(Color.ink)
        .buttonStyle(DockButtonStyle())
        .padding(6)
        .glassEffect(.regular, in: .capsule)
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
            offset: offset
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
