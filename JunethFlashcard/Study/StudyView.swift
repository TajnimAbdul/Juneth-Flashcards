import AppKit
import SwiftUI

/// The study workspace: queue on the left, card on the stage, inspector on request.
struct StudyView: View {
    let session: StudySession
    let exit: () -> Void

    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.tutor) private var tutor
    @Environment(\.showTutorSettings) private var showSettings
    @Environment(\.isUnderSettings) private var isUnderSettings

    @State private var isTutorShown = false
    /// What was last asked for. While the panels are still sliding, it takes effect once they've stopped.
    @State private var wantsTutor = false
    /// How the screen was before the chat opened, which it goes back to.
    @State private var beforeTutor = Layout()

    private struct Layout {
        var isFocused = false
        var isInspectorShown = false
        var isHistoryShown = false
    }

    /// True while the chat has the keyboard, when the card's keys are letters.
    @State private var isWritingToTutor = false
    /// The card's title while it's being typed.
    @State private var naming: Naming?

    /// True while keys go somewhere other than the card.
    private var isTyping: Bool { isWritingToTutor || naming != nil }

    @State private var isInspectorShown = false
    /// True while the inspector fades out.
    @State private var isInspectorFading = false
    /// What was last asked for. A click while the inspector is still fading takes effect once it's gone.
    @State private var wantsInspector = false
    /// The inspector's button, in global coordinates.
    @State private var inspectorButton = CGRect.zero
    /// True while the card's history is in the inspector, in place of the style.
    @State private var isHistoryShown = false
    /// The old version on the card, until it's restored or put away.
    @State private var preview: VersionPreview?
    /// The side that was up before a version was shown.
    @State private var wasFlipped = false
    // Both in global coordinates.
    @State private var previewCard = CGRect.zero
    @State private var previewDock = CGRect.zero
    @State private var isChoosingPainting = false
    /// The card whose properties are up.
    @State private var properties: Shown?

    /// The card in the queue whose prerequisites are up.
    @State private var info: CardInfoPanel.Source?

    private struct Shown: Identifiable { let id: Card.ID }

    /// Holds what's being written on the side of the card that's showing. `nil` when not editing.
    @State private var editor: PageEditor?
    /// The last card added from the queue, which is still being written.
    @State private var newCardID: Card.ID?
    /// The edit button, in global coordinates.
    @State private var editButton = CGRect.zero
    /// The image that fills the window, and whether it's on its way back to the card.
    @State private var enlarged: EnlargedPicture.Item?
    @State private var isEnlargedClosing = false
    @State private var isFocused = false
    @State private var isPointerNearTop = false
    /// True while the panels slide in or out.
    @State private var isRearranging = false
    @State private var progress: Double
    @State private var drag = CGSize.zero
    /// How far the painting has followed the card. After a card is deleted, it comes back without it.
    @State private var paintingDrag = CGSize.zero
    @State private var isDragging = false
    /// How far the card leans, in degrees, after it has hit the chat.
    @State private var tilt = 0.0
    /// True while the card is held against the chat, and letting go would ask the tutor about it.
    @State private var isPushingChat = false
    /// The chat that was closed while studying, if it goes on from card to card. It's opened again.
    @State private var keptChat: TutorChat.ID?
    /// How many times a card has hit the chat.
    @State private var chatHits = 0
    /// The painting's, for the letters that hop in the chat.
    @State private var paintingColors: [RGB] = []
    /// Goes back to false when a drag is cut short too, which doesn't count as ending it.
    @GestureState private var isHeld = false
    /// True while the card is held with the pointer over the study queue, which is when the trash shows.
    @State private var isOverQueue = false
    /// True while the card would be deleted if it were dropped.
    @State private var isOverTrash = false
    /// The add button, which turns into the trash. In global coordinates.
    @State private var trashFrame = CGRect.zero
    @State private var cardSize = CGSize.zero
    /// The last card to leave the stage, on its way out.
    @State private var thrown: Toss?
    /// Says how the last card was rated, until it leaves or the rating is undone. Any before it are on their way out.
    @State private var notes: [RatingNote] = []
    @State private var clock = Date.now
    /// The last card shown. It stays behind the "queue complete" message.
    @State private var stagedID: Card.ID?
    /// Stands in for a card in a deck that has none.
    @State private var noCard = Card(dueOn: .distantFuture)

    private struct Toss: Identifiable {
        enum Exit {
            case thrown(ThrowDirection)
            /// Deleted. `travel` is how far it is to the trash, or `nil` if it wasn't dropped there.
            case binned(travel: CGSize?)
        }

        let id = UUID()
        let card: Card
        let deck: Deck
        let isFlipped: Bool
        let exit: Exit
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
    /// The most width a card takes up. In a small window, it's narrower.
    static let cardWidth: CGFloat = 670
    /// The gap between the edges of the stage and what floats in its top corners: the buttons and the inspector.
    private static let stageInset: CGFloat = 12
    /// The gap between the tops of the stage's buttons and the inspector below them.
    private static let inspectorDrop = TitleBar.controlHeight + Spacing.sm
    /// Room at the bottom of the stage for the dock, which the colour picker stays above.
    private static let dockHeight: CGFloat = 80
    /// Far enough up to take the buttons off the top of the window.
    private static let stageControlsRise: CGFloat = 72
    /// Room above and below the card for the dock.
    private static let cardClearance: CGFloat = 168
    /// Room in the middle of the stage's bottom edge for the dock, which the painting's credit stays clear of.
    private static let dockAllowance: CGFloat = 360
    /// Far enough down to take the credit off the bottom of the window.
    private static let creditDrop: CGFloat = 64
    /// How close to the top of the window the pointer has to be for the exit focus button to show.
    private static let exitFocusReach = TitleBar.height * 2
    /// How far a card shrinks when it's held over the trash.
    private static let trashScale: CGFloat = 0.6

    var body: some View {
        GeometryReader { window in
            let id = session.activeID ?? stagedID
            if let deck = id.flatMap({ store.deck(containing: $0) }) ?? session.deckID.flatMap({ store.deck($0) }) {
                // A card left blank is deleted on the way out, but stays in view until the screen has gone.
                workspace(id.map { store.card($0) ?? Card(id: $0, dueOn: .now) } ?? noCard, deck, in: window.size)
            }
        }
        .ignoresSafeArea()
        .environment(\.pictures, store.pictures)
        .onAppear {
            clock = .now
            progress = activeProgress
        }
        .focusedSceneValue(\.studyActions, isChoosingPainting || isUnderSettings ? nil : actions)
        .onDisappear {
            putAway()
            logStudyTime()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            putAway()
        }
        .background { shortcuts }
        .background {
            LibraryWatcher(session: session, cardsGone: cardsAreGone, cardsAdded: { ids in
                withAnimation(Motion.queue) { session.join(ids.filter { store.card($0) != nil }) }
            }, deckGone: leave)
        }
        .background {
            if let editor { Autosave(editor: editor) { store.write(editor.draft, on: editor.side, of: editor.cardID) } }
        }
        .onChange(of: session.activeID) { _, id in
            // A card that was just added is already being edited.
            if editor?.cardID != id { finishEditing() }
            if naming?.id != id { finishNaming() }
            enlarged = nil
            endPreview()
            if id == nil { isHistoryShown = false }
            guard let id, id != stagedID else { return }
            let last = stagedID
            stagedID = id
            deleteIfBlank(last)
            // Each card has a chat of its own, but one with a deck or nothing attached stays.
            if isTutorShown { tutor?.move(to: id) }
        }
        .onChange(of: isNoteStale) { _, isStale in
            if isStale { dismissNote() }
        }
        .onChange(of: activeProgress) { _, value in
            withAnimation(Motion.dissolve) { progress = value }
        }
    }

    private var activeProgress: Double {
        (session.activeID ?? stagedID).flatMap(store.card)?.mastery.progress ?? 0
    }

    private var actions: StudyActions {
        StudyActions(isFocused: isFocused, toggleFocus: { setFocused(!isFocused) })
    }

    /// Kept apart from the buttons they're shown on, which focus mode takes away. They can't be left to the menu
    /// bar either, as its items stay as they were on the home screen until a menu is opened.
    private var shortcuts: some View {
        Group {
            Button("Edit card", action: toggleEditing)
                .keyboardShortcut("e")
                .disabled(session.isComplete || preview != nil)
            // Reached before the text gets to see the key. It's one button for everything that Escape does, as SwiftUI can
            // lose the key when one button with it goes away while another comes.
            Button("Escape") { escape?() }
                .keyboardShortcut(escape == nil ? nil : .cancelAction)
            Button("Focus mode") { setFocused(!isFocused) }
                .keyboardShortcut(".")
            if tutor != nil {
                Button("Tutor") { showTutor(!isTutorShown) }.keyboardShortcut("j")
            }
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    /// What Escape does now, which is one thing at a time. `nil` leaves the key to whatever is being typed in.
    private var escape: (() -> Void)? {
        // The chat goes before everything but writing on a card, wherever the pointer and the caret are. A menu or an equation
        // that's open in it goes first.
        if isTutorShown, editor == nil, naming == nil { return { if tutor?.closePopup() != true { showTutor(false) } } }
        if info != nil { return { showInfo(nil) } }
        if naming != nil { return nil }
        // The menu's turn comes first, or an open equation's.
        if let editor { return { if !editor.closePopup() { finishEditing() } } }
        if enlarged != nil { return { isEnlargedClosing = true } }
        if preview != nil { return cancelPreview }
        return isFocused && !isTyping ? { setFocused(false) } : nil
    }

    /// Drawn back to front: the painting, the cards, the frosted glass, then the controls.
    private func workspace(_ card: Card, _ deck: Deck, in window: CGSize) -> some View {
        let palette = StudyPalette(card: CardPalette(deck.style, colorScheme, isPlain: deck.painting == nil))
        let stage = stageFrame(in: window), area = TutorLayout(stage: stage, isOpen: isTutorShown).card
        return ZStack(alignment: .topLeading) {
            StudyStage(
                painting: deck.painting,
                blank: palette.blank,
                frost: palette.frost,
                opening: stage,
                openingRadius: isFocused ? 0 : Radius.tile,
                openingBorder: .white.opacity(isFocused ? 0 : colorScheme == .dark ? 0.12 : 0.35),
                progress: progress,
                center: CGPoint(x: area.midX + paintingDrag.width, y: area.midY + paintingDrag.height)
            ) {
                cards(card, deck, in: area, window: window)
                credit(card, deck, palette, in: stage)
                ratingNotes(deck, in: stage, window: window)
            } silhouettes: {
                silhouettes(deck, in: area, window: window)
                ForEach(notes) { note in
                    RatingNoteView.silhouette(of: note).notePlace(note, noteFrame(in: stage), in: window)
                }
            }

            controls(card, deck, palette, stage: stage, area: area)
                .contentTransition(.identity)
            tutorControls(deck, palette, stage: stage, window: window)

            if let info, !isFocused, store.card(info.id) != nil {
                CardInfoPanel(
                    source: info, palette: palette,
                    room: CGRect(x: stage.minX + Self.stageInset, y: stage.minY + Self.stageInset, width: CardInfoPanel.width, height: stage.height - 2 * Self.stageInset),
                    showProperties: { showInfo(nil); properties = Shown(id: info.id) }, close: { showInfo(nil) }
                )
                .id(info.id)
                .transition(.opacity)
            }

            if let editor, let menu = editor.shownMenu {
                SlashMenuView(menu: menu, editor: editor, palette: palette, window: window).id(menu.id)
            }
            if let editor, let equation = editor.equation {
                EquationPanel(equation: equation, editor: editor, palette: palette, window: window).id(equation.id)
            }
            if let editor { PictureBar(editor: editor, palette: palette) }

            if let enlarged {
                EnlargedPicture(
                    item: enlarged, palette: palette.card, window: window, isOpen: !isEnlargedClosing,
                    onClose: { self.enlarged = nil }, close: { isEnlargedClosing = true }
                )
                .id(enlarged.block)
                .transition(.identity)
            }
        }
        .onContinuousHover { phase in
            isPointerNearTop = if case .active(let pointer) = phase { pointer.y < Self.exitFocusReach } else { false }
        }
        .sheet(isPresented: $isChoosingPainting) {
            PaintingPicker(palette: palette) { store.setPainting($0, forDeck: deck.id) }
        }
        .sheet(item: $properties) { CardProperties(id: $0.id) }
    }

    private func stageFrame(in window: CGSize) -> CGRect {
        if isFocused { return CGRect(origin: .zero, size: window) }
        return CGRect(
            x: Self.panelWidth,
            y: Spacing.md,
            width: max(0, window.width - Self.panelWidth - Spacing.md),
            height: max(0, window.height - 2 * Spacing.md)
        )
    }

    // MARK: Cards

    @ViewBuilder
    private func cards(_ card: Card, _ deck: Deck, in stage: CGRect, window: CGSize) -> some View {
        Group {
            if session.isEmpty {
                EmptyDeckCard(style: deck.style)
            } else if session.isComplete {
                QueueCompleteCard(style: deck.style, restart: restart).revealOnAppear()
            } else {
                Flashcard(
                    card: card,
                    deck: deck,
                    isFlipped: session.isFlipped,
                    room: room(in: stage),
                    // A card arriving in the edited one's place starts out plain.
                    editor: editor?.cardID == card.id ? editor : nil,
                    preview: preview,
                    showQuestion: { setFlipped(false) }
                )
                .environment(\.enlarger, Enlarger(current: enlarged?.block, open: enlarge))
                .contextMenu {
                    // While it's being written on, the text has a menu of its own.
                    if editor == nil, preview == nil { Button("Properties", systemImage: "info.circle") { properties = Shown(id: card.id) } }
                }
                .background {
                    if let editor {
                        let kept = [editor.menuFrame, editor.equationFrame, editor.barFrame] + (isFocused ? [] : [editButton])
                        Color.clear.onClickOutside(ignoring: kept, perform: finishEditing)
                    }
                }
                .onGeometryChange(for: CGSize.self, of: \.size) { cardSize = $0 }
                .onGeometryChange(for: CGRect.self) { preview == nil ? .zero : $0.frame(in: .global) } action: { previewCard = $0 }
                .scaleEffect(isOverTrash ? Self.trashScale : 1)
                .pressedOnChat(pressure(in: window), tilt: tilt)
                .offset(drag)
                // While editing, a drag selects text.
                .gesture(moveCard(in: stage, wall: chatWall(in: window)), isEnabled: editor == nil && preview == nil)
                .onChange(of: isHeld) { if !isHeld, isDragging { letGo() } }
                .pointerStyle(editor != nil || preview != nil ? nil : isDragging ? .grabActive : .grabIdle)
                .revealOnAppear(session.turn > 0)
                .id(session.turn)
                .transition(.identity)
            }
        }
        .frame(maxWidth: Self.cardWidth, maxHeight: room(in: stage))
        .padding(.horizontal, Spacing.xl)
        .frame(width: stage.width, height: stage.height)
        .offset(x: stage.minX, y: stage.minY)

        if let thrown {
            leaving(thrown, window: window) {
                if self.thrown?.id == thrown.id { self.thrown = nil }
            } content: {
                Flashcard(card: thrown.card, deck: thrown.deck, isFlipped: thrown.isFlipped)
            }
            .id(thrown.id)
            .transition(.identity)
            .frame(width: thrown.size.width, height: thrown.size.height)
            .position(x: stage.midX + thrown.offset.width, y: stage.midY + thrown.offset.height)
        }
    }

    @ViewBuilder
    private func leaving(
        _ toss: Toss,
        window: CGSize,
        onFinish: @escaping () -> Void,
        @ViewBuilder content: () -> some View
    ) -> some View {
        switch toss.exit {
        case .thrown(let direction):
            ThrownCard(direction: direction, distance: window.width, onFinish: onFinish, content: content)
        case .binned(let travel):
            BinnedCard(
                scale: travel == nil ? 1 : Self.trashScale,
                travel: travel ?? .zero,
                onFinish: onFinish,
                content: content
            )
        }
    }

    /// The most height a card can take up.
    private func room(in stage: CGRect) -> CGFloat { max(200, stage.height - Self.cardClearance) }

    /// Follows the same moves as `cards`.
    @ViewBuilder
    private func silhouettes(_ deck: Deck, in stage: CGRect, window: CGSize) -> some View {
        if !session.isComplete {
            silhouette(in: deck, size: cardSize)
                .scaleEffect(isOverTrash ? Self.trashScale : 1)
                .pressedOnChat(pressure(in: window), tilt: tilt)
                .offset(drag)
                .id(session.turn)
                .transition(.identity)
                .position(x: stage.midX, y: stage.midY)
        }
        if let thrown {
            leaving(thrown, window: window, onFinish: {}) {
                silhouette(in: thrown.deck, size: thrown.size)
            }
            .id(thrown.id)
            .transition(.identity)
            .position(x: stage.midX + thrown.offset.width, y: stage.midY + thrown.offset.height)
        }
    }

    /// Slides under the frost as it comes and goes, so it's down here with the cards and not among the controls.
    private func ratingNotes(_ deck: Deck, in stage: CGRect, window: CGSize) -> some View {
        ForEach(notes) { note in
            RatingNoteView(
                note: note,
                typeface: deck.style.typeface ?? .cardDefault,
                isOnWhite: deck.painting == nil && colorScheme == .light,
                undo: { if note.id == shownNote?.id { undoRating(of: note.cardID) } },
                leave: { if note.id == shownNote?.id { dismissNote() } }
            )
            .notePlace(note, noteFrame(in: stage), in: window)
            .onAppear {
                guard let index = notes.firstIndex(where: { $0.id == note.id && $0.place == .below }) else { return }
                withAnimation(Motion.rise(reduced: reduceMotion)) { notes[index].place = .shown }
            }
        }
    }

    /// The bottom right corner of the stage, above the tutor's button, or beside the chat. In a small window, where the
    /// dock reaches that far, it's above the dock.
    private func noteFrame(in stage: CGRect) -> CGRect {
        let size = RatingNoteView.size, area = TutorLayout(stage: stage, isOpen: isTutorShown).card
        let x = area.maxX - Spacing.md - size.width
        let isBesideDock = x > area.midX + Self.dockAllowance / 2
        // The tutor's button has the corner.
        let corner = tutor == nil || isFocused || isTutorShown ? Spacing.md : Spacing.md + TutorButton.size + Spacing.sm
        return CGRect(
            origin: CGPoint(x: x, y: stage.maxY - (isBesideDock ? corner : max(corner, Self.dockHeight)) - size.height),
            size: size
        )
    }

    private func silhouette(in deck: Deck, size: CGSize) -> some View {
        RoundedRectangle(cornerRadius: Radius.card)
            .fill(CardPalette(deck.style, colorScheme).background)
            .frame(width: size.width, height: size.height)
    }

    // MARK: Controls

    /// In focus mode the opening grows to fill the window. The queue travels as far as the edge beside it, so
    /// the gap between them holds until it is off screen, and the stage's buttons leave over the top. The
    /// inspector floats over the stage, below those buttons. It appears at once, and fades out.
    private func controls(_ card: Card, _ deck: Deck, _ palette: StudyPalette, stage: CGRect, area: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            if isFocused {
                exitFocusButton(palette)
                    // The glass goes with the text, which can be dark on a dark stage and light on a white one.
                    .environment(\.colorScheme, palette.sheetScheme)
                    .updatesAtOnce(with: card.id)
                    // VoiceOver can't bring the pointer to it. Escape works either way.
                    .opacity(isPointerNearTop || isVoiceOverOn ? 1 : 0)
                    .animation(Motion.settle(0.2), value: isPointerNearTop)
                    .padding(.trailing, Spacing.md)
                    .frame(height: TitleBar.height)
                    // In the corner of the stage, or beside the top left corner of the chat.
                    .frame(width: isTutorShown ? tutorFrame(in: stage).minX - stage.minX : stage.width, alignment: .trailing)
                    // Waits for the stage's buttons to clear its corner.
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.2)),
                        removal: .opacity.animation(Motion.state)
                    ))
            } else {
                StudyQueuePanel(
                    session: session,
                    palette: palette,
                    exit: leave,
                    // A review draws on every deck, so there is no one deck to add to.
                    addCard: session.deckID == nil ? nil : { addCard() },
                    trash: trash,
                    trashFrame: $trashFrame,
                    undoRating: { undoRating(of: $0) },
                    delete: { delete($0) },
                    showProperties: { properties = Shown(id: $0) },
                    infoID: info?.id,
                    showInfo: { showInfo($0.id == info?.id ? nil : $0) }
                )
                    .frame(width: Self.panelWidth)
                    // A card dragged out of the queue passes over the rest.
                    .zIndex(1)
                    .transition(.offset(x: -Self.panelWidth))
                if isInspectorShown {
                    InspectorPanel(
                        card: card,
                        deck: deck,
                        palette: palette,
                        pickerRoom: stage.height - Self.stageInset - Self.inspectorDrop - Self.dockHeight,
                        toggle: inspectorButton,
                        choosePainting: { isChoosingPainting = true },
                        deleteCard: session.isComplete ? nil : { if let id = session.activeID { delete(id) } },
                        isHistoryShown: isHistoryShown,
                        preview: preview,
                        previewFrames: preview == nil ? [] : [previewCard, previewDock],
                        showHistory: showHistory,
                        selectVersion: showVersion,
                        close: { showInspector(false) }
                    )
                        .updatesAtOnce(with: card.id)
                        .padding(Self.stageInset)
                        .padding(.top, Self.inspectorDrop)
                        .frame(width: stage.width, height: stage.height, alignment: .topTrailing)
                        .offset(x: stage.minX, y: stage.minY)
                        .transition(.opacity)
                }
                stageControls(card, deck.style.typeface ?? .cardDefault, palette)
                    .environment(\.colorScheme, palette.sheetScheme)
                    .updatesAtOnce(with: card.id)
                    .padding(Self.stageInset)
                    .frame(width: stage.width)
                    .offset(x: stage.minX, y: stage.minY)
                    .transition(.offset(y: -Self.stageControlsRise))
            }

            if !session.isComplete {
                Group {
                    if let preview {
                        previewControls(preview, deck.style.typeface ?? .cardDefault, palette)
                    } else {
                        dock(deck.style.typeface ?? .cardDefault, palette)
                    }
                }
                    .environment(\.colorScheme, palette.sheetScheme)
                    .updatesAtOnce(with: card.id)
                    .padding(.bottom, 20)
                    .frame(width: area.width, height: area.height, alignment: .bottom)
                    .offset(x: area.minX, y: area.minY)
            }
        }
    }

    /// The tutor's button in the bottom right corner of the stage, or its chat, which goes up to the stage's buttons.
    @ViewBuilder
    private func tutorControls(_ deck: Deck, _ palette: StudyPalette, stage: CGRect, window: CGSize) -> some View {
        if let tutor {
            if isTutorShown {
                let frame = tutorFrame(in: stage), wall = reduceMotion ? nil : chatWall(in: window)
                TutorPanel(
                    tutor: tutor,
                    look: ChatLook(palette, deck.style.typeface ?? .cardDefault),
                    isWriting: $isWritingToTutor,
                    card: session.activeID ?? stagedID,
                    hasSeenAnswer: session.hasSeenAnswer,
                    openSettings: showSettings,
                    close: { showTutor(false) },
                    knock: ChatKnock(
                        bulge: GlassBulge(
                            depth: wall?.bulge(at: drag.width) ?? 0,
                            y: stage.midY + drag.height - frame.minY,
                            reach: max(120, cardSize.height * 0.6)
                        ),
                        offer: isPushingChat ? session.activeID.map(question) : nil,
                        hits: chatHits
                    ),
                    hopColors: paintingColors
                )
                .task(id: deck.painting) {
                    paintingColors = []
                    if let painting = deck.painting, let image = await ArtworkImages.shared.backdrop(of: painting) { paintingColors = await image.vividColors() }
                }
                // Gives the keys back to the card.
                .onClickOutside(ignoring: []) { isWritingToTutor = false }
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX + (wall?.shift(at: drag.width) ?? 0), y: frame.minY)
                .transition(.offset(x: frame.width + Spacing.xl).combined(with: .opacity))
            } else if !isFocused {
                TutorButton(tutor: tutor, card: session.activeID ?? stagedID, kept: keptChat, tint: palette.control, text: palette.text, muted: palette.muted, hoverLight: palette.hoverLight) { showTutor(true) }
                    .environment(\.colorScheme, palette.sheetScheme)
                    .padding(Spacing.md)
                    .frame(width: stage.width, height: stage.height, alignment: .bottomTrailing)
                    .offset(x: stage.minX, y: stage.minY)
                    .transition(.opacity)
            }
        }
    }

    private func tutorFrame(in stage: CGRect) -> CGRect {
        TutorLayout(stage: stage, isOpen: true).panel(below: isFocused ? Self.stageInset : Self.stageInset + Self.inspectorDrop)
    }

    /// The chat comes with focus mode, so there's room for it and the card. Closing it puts the screen back as it was.
    private func showTutor(_ isShown: Bool) {
        guard let tutor else { return }
        wantsTutor = isShown
        guard isShown != isTutorShown, !isRearranging else { return }
        if isShown {
            finishEditing()
            finishNaming()
            enlarged = nil
            info = nil
            cancelPreview()
            wantsInspector = false
            beforeTutor = Layout(isFocused: isFocused, isInspectorShown: isInspectorShown, isHistoryShown: isHistoryShown)
            if !(tutor.isStaying && tutor.conversation.id == keptChat) { tutor.follow(session.activeID ?? stagedID) }
        } else {
            keptChat = tutor.isStaying ? tutor.conversation.id : nil
        }
        rearrange {
            isTutorShown = isShown
            isFocused = isShown || beforeTutor.isFocused
            if isShown {
                (isInspectorShown, isHistoryShown) = (false, false)
            } else if beforeTutor.isInspectorShown, !isFocused {
                (isInspectorShown, isHistoryShown) = (true, beforeTutor.isHistoryShown)
                wantsInspector = true
            }
        }
        isWritingToTutor = isShown
    }

    /// The buttons in the stage's top corners.
    private func stageControls(_ card: Card, _ typeface: Typeface, _ palette: StudyPalette) -> some View {
        HStack {
            Button(action: leave) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .glassCircle(TitleBar.controlHeight, tint: palette.control, hoverLight: palette.hoverLight)
            }
            .help("Back to all decks")
            .accessibilityLabel("Back to all decks")

            if !session.isEmpty, !session.isComplete {
                CardNameCapsule(card: card, typeface: typeface, palette: palette, naming: $naming, finish: finishNaming)
                    // A long title gets all the room there is before it's cut off.
                    .layoutPriority(1)
            }

            Spacer(minLength: Spacing.md)

            viewControls(palette)
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.text)
    }

    /// Focus mode, editing and the inspector, side by side in one capsule.
    private func viewControls(_ palette: StudyPalette) -> some View {
        HStack(spacing: 0) {
            Button { setFocused(true) } label: {
                viewControlIcon("viewfinder", shortcut: "⌘.", palette)
            }
            .help("Enter focus mode")
            .accessibilityLabel("Enter focus mode")

            Button(action: toggleEditing) {
                viewControlIcon("pencil", shortcut: editor == nil ? "⌘E" : "esc", palette, isSelected: editor != nil)
            }
            .disabled(session.isComplete || preview != nil)
            .opacity(session.isComplete || preview != nil ? 0.4 : 1)
            .accessibilityAddTraits(editor != nil ? .isSelected : [])
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { editButton = $0 }
            .help(editor != nil ? "Finish editing" : "Edit card")
            .accessibilityLabel(editor != nil ? "Finish editing" : "Edit card")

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

    private func viewControlIcon(
        _ symbol: String,
        shortcut: String? = nil,
        _ palette: StudyPalette,
        isSelected: Bool = false
    ) -> some View {
        ShortcutLabel(shortcut: shortcut, color: palette.muted) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 46, height: TitleBar.controlHeight)
        }
        .lightsUp(in: .capsule, palette.hoverLight, inset: 3)
        .background {
            if isSelected { Capsule().fill(palette.controlSelected).padding(3) }
        }
        .contentShape(.rect)
    }

    private func exitFocusButton(_ palette: StudyPalette) -> some View {
        Button { setFocused(false) } label: {
            ShortcutLabel(shortcut: "⌘.", color: palette.muted) {
                Label("Exit focus", systemImage: "arrow.down.right.and.arrow.up.left")
                    .textStyle(.labelSmall)
                    .foregroundStyle(palette.text)
                    .padding(.horizontal, Spacing.md)
                    .frame(height: 30)
            }
            .glassCapsule(tint: palette.control, hoverLight: palette.hoverLight)
        }
        .buttonStyle(.plain)
    }

    /// Who made the painting. It slides under the frost as it comes and goes, like the notes, and isn't taken away for the
    /// same reason. With the chat open, the dock moves over to where it is.
    @ViewBuilder
    private func credit(_ card: Card, _ deck: Deck, _ palette: StudyPalette, in stage: CGRect) -> some View {
        // Nothing to credit until some of the painting shows.
        if let artwork = deck.painting, card.mastery.progress > 0 {
            let isShown = !isFocused && !isTutorShown
            PaintingCredit(artwork: artwork, palette: palette)
                .environment(\.colorScheme, palette.sheetScheme)
                .contentTransition(.identity)
                .accessibilityHidden(!isShown)
                .frame(maxWidth: max(120, (stage.width - Self.dockAllowance) / 2), alignment: .leading)
                .padding(Spacing.md)
                .frame(width: stage.width, height: stage.height, alignment: .bottomLeading)
                .offset(x: stage.minX, y: stage.minY + (isShown ? 0 : Self.creditDrop))
        }
    }

    /// The ratings and Show answer are both always there, so they stay in the middle of the capsule as it changes width.
    private func dock(_ typeface: Typeface, _ palette: StudyPalette) -> some View {
        SwapLayout(shown: session.isFlipped ? 0 : 1) {
            HStack(spacing: 2) {
                ForEach(Rating.allCases) { rating in
                    if rating != Rating.allCases.first { DockDivider() }
                    Button { rate(rating) } label: {
                        ShortcutLabel(shortcut: String(rating.key), color: palette.muted) {
                            Text(rating.label).textStyle(.label.face(typeface))
                                .padding(.horizontal, Spacing.md)
                                .frame(height: DockButtonStyle.height)
                        }
                    }
                    .buttonStyle(DockButtonStyle(padding: 0, hoverLight: palette.hoverLight))
                    // While editing, they're letters like any other.
                    .keyboardShortcut(session.isFlipped && editor == nil && enlarged == nil && !isTyping ? KeyboardShortcut(KeyEquivalent(Character(rating.key.lowercased())), modifiers: []) : nil)
                }
            }
            .swapped(in: session.isFlipped)

            Button { setFlipped(true) } label: { Text("Show answer").textStyle(.labelLarge.face(typeface)) }
                .buttonStyle(DockButtonStyle(padding: Spacing.lg, hoverLight: palette.hoverLight))
                .swapped(in: !session.isFlipped)
        }
        .foregroundStyle(palette.text)
        .modifier(DockGlass(tint: palette.control))
        .animation(Motion.settle(0.32), value: session.isFlipped)
        .background { flipShortcut }
    }

    /// Takes the dock's place while an old version is on the card.
    private func previewControls(_ preview: VersionPreview, _ typeface: Typeface, _ palette: StudyPalette) -> some View {
        HStack(spacing: 2) {
            // The inspector can cover the card's own way back.
            Button { setFlipped(!session.isFlipped) } label: {
                Text(session.isFlipped ? "Show question" : "Show answer").textStyle(.label.face(typeface))
            }
            DockDivider()
            Button { restore(preview.version) } label: { Text("Restore").textStyle(.labelLarge.face(typeface)) }
                .disabled(isCurrent(preview.version))
                .help(isCurrent(preview.version) ? "This is what the card says now" : "Write this version on the card again")
            DockDivider()
            Button(action: cancelPreview) {
                ShortcutLabel(shortcut: "esc", color: palette.muted) {
                    Text("Cancel").textStyle(.labelLarge.face(typeface))
                        .padding(.horizontal, Spacing.lg)
                        .frame(height: DockButtonStyle.height)
                }
            }
            .buttonStyle(DockButtonStyle(padding: 0, hoverLight: palette.hoverLight))
        }
        .foregroundStyle(palette.text)
        .buttonStyle(DockButtonStyle(padding: Spacing.lg, hoverLight: palette.hoverLight))
        .modifier(DockGlass(tint: palette.control))
        .animation(Motion.settle(0.32), value: session.isFlipped)
        .background { flipShortcut }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { previewDock = $0 }
    }

    /// Space turns the card over in either direction. With an image enlarged, it puts that away, as in the Finder.
    private var flipShortcut: some View {
        Button("Flip card") { if enlarged != nil { isEnlargedClosing = true } else { setFlipped(!session.isFlipped) } }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(editor != nil || isTyping)
            .opacity(0)
            .accessibilityHidden(true)
    }

    /// The painting follows the card as it's dragged, then both spring back, unless it's dropped on the trash. With the chat
    /// open, a card that's thrown or pushed to the right hits that and bounces off.
    private func moveCard(in stage: CGRect, wall: ChatWall?) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .updating($isHeld) { _, isHeld, _ in isHeld = true }
            .onChanged { value in
                isDragging = true
                let limit = CGSize(width: max(120, stage.width * 0.45), height: max(120, stage.height * 0.45))
                let width = min(limit.width, max(-limit.width, value.translation.width)), wasTouching = wall?.isTouched(at: drag.width)
                drag = CGSize(
                    width: wall?.travel(width) ?? width,
                    height: min(limit.height, max(-limit.height, value.translation.height))
                )
                paintingDrag = drag
                if let wall, wall.isTouched(at: drag.width), wasTouching == false { Self.tap(.alignment) }
                let isPushing = wall?.isPushed(by: value.translation.width) ?? false
                if isPushing != isPushingChat { isPushingChat = isPushing }
                // Everything beside the stage, and nothing in focus mode, when the stage fills the window.
                isOverQueue = CGRect(x: 0, y: 0, width: stage.minX, height: stage.maxY + Spacing.md).contains(value.location)
                let isOver = isTrash(at: value.location)
                if isOver != isOverTrash { withAnimation(Motion.hover) { isOverTrash = isOver } }
            }
            .onEnded { value in
                guard isTrash(at: value.location), let id = session.activeID else {
                    if let wall, wall.isHit(from: value.translation, predicted: value.predictedEndTranslation, velocity: value.velocity) {
                        return throwAtChat(wall, speed: value.velocity.width)
                    }
                    return letGo()
                }
                isDragging = false
                delete(id, travel: CGSize(
                    width: trashFrame.midX - stage.midX - drag.width,
                    height: trashFrame.midY - stage.midY - drag.height
                ))
            }
    }

    /// - Parameter hasHit: Whether the card comes off the chat, which sends it back harder.
    private func letGo(hasHit: Bool = false) {
        isDragging = false
        isPushingChat = false
        let spring = hasHit ? Animation.interpolatingSpring(stiffness: 230, damping: 11, initialVelocity: 6) : .interpolatingSpring(stiffness: 260, damping: 14)
        withAnimation(reduceMotion ? .easeOut(duration: 0.18) : spring) {
            drag = .zero
            paintingDrag = .zero
            tilt = 0
            isOverTrash = false
        }
    }

    // MARK: Throwing the card at the chat

    /// `nil` while there's no chat to hit.
    private func chatWall(in window: CGSize) -> ChatWall? {
        guard isTutorShown, cardSize.width > 0 else { return nil }
        let stage = stageFrame(in: window), area = TutorLayout(stage: stage, isOpen: true).card
        return ChatWall(card: area.midX + cardSize.width / 2, chat: tutorFrame(in: stage).minX)
    }

    private func pressure(in window: CGSize) -> CGFloat { reduceMotion ? 0 : chatWall(in: window)?.pressure(at: drag.width) ?? 0 }

    /// Sends the card the rest of the way into the chat, where it leaves a question about itself.
    private func throwAtChat(_ wall: ChatWall, speed: CGFloat) {
        guard let id = session.activeID else { return letGo() }
        guard !reduceMotion else {
            letGo()
            return askTutor(about: id)
        }
        isDragging = false
        withAnimation(.easeIn(duration: wall.flight(from: drag.width, speed: speed))) {
            drag.width = wall.deepest
            paintingDrag.width = wall.deepest
            // It rocks as it comes off, the other way if it hit lower down.
            tilt = drag.height > 0 ? -2.2 : 2.2
        } completion: {
            if isTutorShown, session.activeID == id {
                Self.tap(.levelChange)
                chatHits += 1
                askTutor(about: id)
            }
            // It may have been caught again.
            if !isDragging { letGo(hasHit: true) }
        }
    }

    /// Puts a question about the card in the box, for the learner to send or change.
    private func askTutor(about id: Card.ID) {
        guard let tutor else { return }
        tutor.take(id, asking: question(about: id))
        isWritingToTutor = true
    }

    private func question(about id: Card.ID) -> String { Conversation.question(hasSeenAnswer: session.hasSeenAnswer(of: id)) }

    /// Felt on a trackpad.
    private static func tap(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }

    /// What the add button shows. It stays a trash until a card dropped on it has gone in.
    private var trash: TrashState {
        if case .binned(.some) = thrown?.exit { return .targeted }
        return isOverTrash ? .targeted : isDragging && isOverQueue ? .shown : .hidden
    }

    /// The add button is there only when one deck is being studied, and not in focus mode.
    private func isTrash(at point: CGPoint) -> Bool {
        session.deckID != nil && !isFocused && trashFrame.contains(point)
    }

    // MARK: Actions

    private func enlarge(_ block: Block.ID, _ picture: Picture, from frame: CGRect) {
        isEnlargedClosing = false
        enlarged = EnlargedPicture.Item(block: block, picture: picture, start: frame)
    }

    private func toggleEditing() {
        enlarged = nil
        finishNaming()
        if editor != nil { return finishEditing() }
        guard preview == nil else { return }
        if let card = session.activeID.flatMap(store.card) { edit(card) }
    }

    /// Opens the side that's showing to be written on.
    private func edit(_ card: Card) {
        let editor = PageEditor(card, side: session.isFlipped ? .back : .front, pictures: store.pictures)
        editor.finish = finishEditing
        self.editor = editor
        store.cardBeingWritten = card.id
    }

    private func finishEditing() {
        guard let editor else { return }
        self.editor = nil
        store.cardBeingWritten = nil
        store.write(editor.finished(), on: editor.side, of: editor.cardID)
    }

    private func finishNaming() {
        guard let naming else { return }
        self.naming = nil
        // The AI can have given it one in the meantime, which stays unless something was typed.
        if naming.name != naming.original { store.setNames([naming.id: naming.name]) }
    }

    /// Adds a blank card to the deck and opens it to be written. Returns `nil` if the card showing is still
    /// blank, which is opened instead.
    private func addCard() -> Card.ID? {
        guard let deckID = session.deckID else { return nil }
        finishEditing()
        if let id = session.activeID, let card = store.card(id), card.isBlank {
            session.isFlipped = false
            edit(card)
            return nil
        }
        // Both at once. In between, `LibraryWatcher` would take it for a card of Claude's and add it as well.
        let added = withAnimation(Motion.flip(reduced: reduceMotion)) {
            let id = store.addBlankCard(toDeck: deckID)
            if let id { session.add(id) }
            return id
        }
        guard let id = added else { return nil }
        newCardID = id
        if let card = store.card(id) { edit(card) }
        return id
    }

    /// Goes on editing a new card when it's turned to a side with nothing on it.
    private func continueNewCard() {
        guard let id = newCardID, id == session.activeID, editor == nil, preview == nil, let card = store.card(id),
              card[session.isFlipped ? .back : .front].isBlank else { return }
        edit(card)
    }

    /// A new card that was never written on isn't kept.
    private func deleteIfBlank(_ id: Card.ID?) {
        guard let id, let card = store.card(id), card.isBlank else { return }
        withAnimation(Motion.queue) { session.remove(id) }
        store.deleteCard(id)
    }

    /// Deletes a card and brings up the next one. Pass `travel` for one dropped on the trash.
    private func delete(_ id: Card.ID, travel: CGSize? = nil) {
        finishEditing()
        guard let card = store.card(id), let deck = store.deck(containing: id) else { return }
        if id == session.activeID { shrinkAway(card, deck, travel: travel) }
        withAnimation(Motion.queue) { session.delete(id) }
        store.deleteCard(id)
        moveOnIfEmpty()
    }

    /// Claude has deleted some of the session's cards. The next one comes up, as when the learner does it.
    private func cardsAreGone(_ ids: [Card.ID]) {
        // The one on the stage goes last, so that a card that's gone too can't come up after it.
        for id in ids.filter({ $0 != session.activeID }) + ids.filter({ $0 == session.activeID }) {
            if id == session.activeID, let item = store.binnedItems.first(where: { $0.cards.contains { $0.id == id } }),
               let card = item.cards.first(where: { $0.id == id }),
               let deck = item.decks.first(where: { $0.cards.contains { $0.id == id } }) ?? item.decks.first {
                shrinkAway(card, deck)
            }
            withAnimation(Motion.queue) { session.delete(id) }
        }
        if stagedID.map({ store.card($0) == nil }) ?? true { moveOnIfEmpty() }
    }

    /// Leaves a copy of the card on the stage, on its way out.
    private func shrinkAway(_ card: Card, _ deck: Deck, travel: CGSize? = nil) {
        thrown = Toss(
            card: card,
            deck: deck,
            isFlipped: session.isFlipped,
            exit: .binned(travel: travel),
            offset: drag,
            size: cardSize
        )
        // Before the next card comes up, or it would slide in from where this one was dropped.
        drag = .zero
        isOverTrash = false
        withAnimation(Motion.dissolve) { paintingDrag = .zero }
    }

    private func moveOnIfEmpty() {
        guard session.activeID == nil else { return }
        // With no card to come up, the last one reviewed stays behind the message.
        stagedID = session.reviewed.last
        // A review of cards that are all gone has nothing left to show.
        if stagedID == nil, session.deckID == nil { leave() }
    }

    private func putAway() {
        finishNaming()
        finishEditing()
        deleteIfBlank(stagedID)
    }

    /// Saves before the home screen shows, as it has the deck on it.
    private func leave() {
        putAway()
        exit()
    }

    private func showInfo(_ source: CardInfoPanel.Source?) {
        withAnimation(Motion.state) { info = source }
    }

    private func setFocused(_ isFocused: Bool) {
        finishNaming()
        enlarged = nil
        info = nil
        if isFocused {
            wantsInspector = false
            cancelPreview()
        }
        rearrange {
            self.isFocused = isFocused
            if isFocused {
                isInspectorShown = false
                isHistoryShown = false
            }
        }
    }

    /// Slides the panels to a new layout. Ignored until the last slide has finished: reversing one midway
    /// adds a second set of panels while the first is still leaving.
    private func rearrange(_ change: () -> Void) {
        guard !isRearranging else { return }
        isRearranging = true
        withAnimation(.smooth(duration: 0.35), completionCriteria: .logicallyComplete, change) {
            isRearranging = false
            if wantsTutor != isTutorShown { showTutor(wantsTutor) }
        }
    }

    /// Kept apart from `rearrange`, so a click on Focus that closes the inspector also enters focus mode.
    private func showInspector(_ isShown: Bool) {
        wantsInspector = isShown
        guard !isInspectorFading, isShown != isInspectorShown else { return }
        if isShown {
            isInspectorShown = true
            return
        }
        cancelPreview()
        isInspectorFading = true
        withAnimation(Motion.state, completionCriteria: .logicallyComplete) {
            isInspectorShown = false
        } completion: {
            isInspectorFading = false
            // It opens on the style next time.
            isHistoryShown = false
            showInspector(wantsInspector)
        }
    }

    // MARK: History

    private func showHistory(_ isShown: Bool) {
        // Saved first, so that it's in the list.
        finishEditing()
        cancelPreview()
        withAnimation(Motion.queue) { isHistoryShown = isShown }
    }

    /// Puts an old version on the card, turned to the side it changed. Nothing is written until it's restored.
    private func showVersion(_ version: CardHistory.Entry) {
        guard session.activeID != nil else { return }
        finishEditing()
        if preview == nil { wasFlipped = session.isFlipped }
        withAnimation(Motion.state) { preview = VersionPreview(version) }
        if version.sides.count == 1, let side = version.sides.first, session.isFlipped != (side == .back) {
            withAnimation(Motion.flip(reduced: reduceMotion)) { session.isFlipped = side == .back }
        }
    }

    /// Asked each time, as Claude can write on the card while an old version is shown.
    private func isCurrent(_ version: CardHistory.Entry) -> Bool {
        session.activeID.flatMap(store.card)?.text.isSame(as: version.text) ?? true
    }

    private func restore(_ version: CardHistory.Entry) {
        guard let id = session.activeID else { return }
        endPreview()
        store.restore(version, on: id)
    }

    /// Goes back to what's on the card, on the side that was up.
    private func cancelPreview() {
        guard preview != nil else { return }
        endPreview()
        guard session.isFlipped != wasFlipped else { return }
        withAnimation(Motion.flip(reduced: reduceMotion)) { session.isFlipped = wasFlipped }
    }

    private func endPreview() {
        guard preview != nil else { return }
        withAnimation(Motion.state) { preview = nil }
    }

    private func setFlipped(_ isFlipped: Bool) {
        finishEditing()
        withAnimation(Motion.flip(reduced: reduceMotion), completionCriteria: .logicallyComplete) {
            session.isFlipped = isFlipped
        } completion: {
            continueNewCard()
        }
    }

    private func rate(_ rating: Rating) {
        finishEditing()
        guard preview == nil, session.isFlipped, let id = session.activeID, let card = store.card(id),
              let deck = store.deck(containing: id) else { return }
        let offset = drag
        let outcome = withAnimation(Motion.queue) { session.rate(rating) }
        drag = .zero
        paintingDrag = .zero
        thrown = Toss(
            card: card,
            deck: deck,
            isFlipped: true,
            exit: .thrown(outcome == .requeued ? .left : .right),
            offset: offset,
            size: cardSize
        )
        store.recordReview(of: id, rating: rating, comesBack: outcome == .requeued)
        showNote(RatingNote(cardID: id, rating: rating, days: outcome == .requeued ? nil : store.daysUntilDue(id)))
        logStudyTime()
    }

    /// Takes back a card's last rating and brings it up to be rated again.
    private func undoRating(of id: Card.ID) {
        finishEditing()
        guard session.canUndo(id), store.card(id) != nil else { return }
        if thrown?.card.id == id { thrown = nil }
        drag = .zero
        paintingDrag = .zero
        withAnimation(Motion.queue) { session.undo(id) }
        store.undoReview(of: id)
        if shownNote?.cardID == id { dismissNote() }
    }

    private var shownNote: RatingNote? { notes.last { $0.place != .gone } }

    /// The one before it leaves as this one comes up.
    private func showNote(_ note: RatingNote) {
        dismissNote()
        notes.append(note)
    }

    private func dismissNote() {
        guard let index = notes.lastIndex(where: { $0.place != .gone }) else { return }
        let id = notes[index].id
        withAnimation(Motion.leave(reduced: reduceMotion), completionCriteria: .logicallyComplete) {
            notes[index].place = .gone
        } completion: {
            notes.removeAll { $0.id == id }
        }
    }

    /// True once there's nothing left to undo, as after a restart or when the card is deleted.
    private var isNoteStale: Bool { shownNote.map { !session.canUndo($0.cardID) } ?? false }

    private func restart() {
        withAnimation(Motion.queue) { session.restart() }
    }

    /// Adds the time since the last rating. Long gaps are capped, as the learner has likely stepped away.
    private func logStudyTime() {
        store.addStudyTime(min(300, Date.now.timeIntervalSince(clock)))
        clock = .now
    }
}

/// Keeps the session in step with what Claude does to the library. The learner's own changes are made to both at once,
/// so there's nothing to do for them. Kept apart, so the rest isn't redrawn with every change.
private struct LibraryWatcher: View {
    let session: StudySession
    let cardsGone: ([Card.ID]) -> Void
    let cardsAdded: ([Card.ID]) -> Void
    let deckGone: () -> Void

    @Environment(LibraryStore.self) private var store

    var body: some View {
        let deck = session.deckID.flatMap { store.deck($0) }
        let isDeckGone = session.deckID != nil && deck == nil
        let known = Set(store.decks.flatMap(\.cards).map(\.id)), listed = Set(session.allCards)
        Color.clear
            .accessibilityHidden(true)
            .onChange(of: isDeckGone) { if isDeckGone { deckGone() } }
            .onChange(of: isDeckGone ? [] : session.allCards.filter { !known.contains($0) }) { _, gone in
                if !gone.isEmpty { cardsGone(gone) }
            }
            // A review under way stays as it is.
            .onChange(of: deck?.cards.map(\.id).filter { !listed.contains($0) } ?? []) { _, added in
                if !added.isEmpty { cardsAdded(added) }
            }
    }
}

/// Saves the page once the learner stops typing for a moment. Kept apart, so the rest isn't redrawn with every letter.
private struct Autosave: View {
    let editor: PageEditor
    let save: () -> Void

    static let pause = Duration.seconds(2)

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .task(id: editor.page.blocks) {
                try? await Task.sleep(for: Self.pause)
                if !Task.isCancelled { save() }
            }
    }
}

private extension View {
    /// Shows a new card's details straight away. Animating this much glass along with the card and the
    /// painting drops frames.
    func updatesAtOnce(with card: Card.ID) -> some View {
        transaction(value: card) { $0.animation = nil }
    }
}
