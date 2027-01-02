import SwiftUI

/// Everything the learner can set for the whole app, as a deck of cards, one for each section. It looks and moves like a
/// deck that's being studied, but there's nothing to answer: Next throws the card away and brings up the one after it.
struct SettingsView: View {
    let key: TutorKey
    /// A study session holds on to its cards, so the review and the library can't be changed under it.
    let isStudying: Bool
    let close: () -> Void

    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.hasTrafficLights) private var hasTrafficLights
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    @State private var section: SettingsSection
    /// Goes up with each card that's thrown.
    @State private var turn = 0
    @State private var thrown: Toss?
    @State private var cardSize = CGSize.zero
    @State private var scrolled: CGFloat = 0
    /// True while something is being typed on the card, when Space is a letter.
    @State private var isTyping = false
    /// True while the card itself is being written on.
    @State private var isEditing = false
    /// The pencil, in global coordinates.
    @State private var editButton = CGRect.zero

    @State private var drag = CGSize.zero
    @State private var isDragging = false
    /// Goes back to false when a drag is cut short too, which doesn't count as ending it.
    @GestureState private var isHeld = false

    /// How much of the painting shows. It's saved once the slider has stopped, as that writes the whole library.
    @State private var reveal: Double?

    @State private var isInspectorShown = false
    /// The inspector's button, in global coordinates.
    @State private var inspectorButton = CGRect.zero
    @State private var isChoosingPainting = false
    @State private var isFocused = false
    @State private var isPointerNearTop = false

    private struct Toss: Identifiable {
        let id = UUID()
        let section: SettingsSection
        let offset: CGSize
        let size: CGSize
        let scrolled: CGFloat
    }

    init(key: TutorKey, isStudying: Bool, start: SettingsSection = .general, close: @escaping () -> Void = {}) {
        (self.key, self.isStudying, self.close) = (key, isStudying, close)
        _section = State(initialValue: start)
    }

    // The same as on the study screen.
    private static let panelWidth: CGFloat = 288
    private static let stageInset: CGFloat = 12
    private static let inspectorDrop = TitleBar.controlHeight + Spacing.sm
    private static let dockHeight: CGFloat = 80
    private static let cardClearance: CGFloat = 168
    private static let dockAllowance: CGFloat = 360

    var body: some View {
        GeometryReader { window in screen(store.settingsDeck, in: window.size) }
            .ignoresSafeArea()
            .background { shortcuts }
            .onPreferenceChange(IsTypingSetting.self) { isTyping = $0 }
            .task(id: reveal) {
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { saveReveal() }
            }
            .onDisappear(perform: saveReveal)
    }

    private var shownReveal: Double { reveal ?? store.settingsReveal }

    private func saveReveal() {
        if let reveal, reveal != store.settingsReveal { store.settingsReveal = reveal }
    }

    private var shortcuts: some View {
        Group {
            // One button for all that Escape does, as on the study screen.
            Button("Escape") { if isEditing { edit(false) } else if isFocused { focus(false) } else { close() } }.keyboardShortcut(.cancelAction)
            Button("Edit card") { edit(!isEditing) }.keyboardShortcut("e").disabled(!section.isEditable)
            Button("Focus mode") { focus(!isFocused) }.keyboardShortcut(".")
            Button("Next card", action: next).keyboardShortcut(.space, modifiers: []).disabled(isTyping)
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    // MARK: Layers

    private func screen(_ deck: Deck, in window: CGSize) -> some View {
        let palette = StudyPalette(card: CardPalette(deck.style, colorScheme, isPlain: deck.painting == nil))
        let stage = stageFrame(in: window)
        return ZStack(alignment: .topLeading) {
            StudyStage(
                painting: deck.painting,
                blank: palette.blank,
                frost: palette.frost,
                opening: stage,
                openingRadius: isFocused ? 0 : Radius.tile,
                openingBorder: .white.opacity(isFocused ? 0 : colorScheme == .dark ? 0.12 : 0.35),
                progress: shownReveal,
                center: CGPoint(x: stage.midX + drag.width, y: stage.midY + drag.height)
            ) {
                cards(deck, in: stage, window: window)
                credit(deck, palette, in: stage)
            } silhouettes: {
                silhouettes(deck, in: stage, window: window)
            }
            controls(deck, palette, stage: stage).contentTransition(.identity)
        }
        .onContinuousHover { phase in
            isPointerNearTop = if case .active(let pointer) = phase { pointer.y < 2 * TitleBar.height } else { false }
        }
        .sheet(isPresented: $isChoosingPainting) {
            PaintingPicker(palette: palette) { store.setPainting($0, forDeck: deck.id) }
        }
    }

    private func stageFrame(in window: CGSize) -> CGRect {
        if isFocused { return CGRect(origin: .zero, size: window) }
        return CGRect(
            x: Self.panelWidth, y: Spacing.md,
            width: max(0, window.width - Self.panelWidth - Spacing.md), height: max(0, window.height - 2 * Spacing.md)
        )
    }

    // MARK: Cards

    @ViewBuilder private func cards(_ deck: Deck, in stage: CGRect, window: CGSize) -> some View {
        let room = max(200, stage.height - Self.cardClearance)
        SettingsCard(section: section, deck: deck, key: key, isStudying: isStudying, isEditing: isEditing, room: room, scrolled: { scrolled = $0 }, close: close)
            .onGeometryChange(for: CGSize.self, of: \.size) { cardSize = $0 }
            .background {
                if isEditing { Color.clear.onClickOutside(ignoring: isFocused ? [] : [editButton]) { edit(false) } }
            }
            .offset(drag)
            // While editing, a drag selects text.
            .gesture(moveCard(in: stage), isEnabled: !isEditing)
            .onChange(of: isHeld) { if !isHeld, isDragging { letGo() } }
            .pointerStyle(isEditing ? nil : isDragging ? .grabActive : .grabIdle)
            .revealOnAppear(turn > 0)
            .id(turn)
            .transition(.identity)
            .frame(maxWidth: StudyView.cardWidth, maxHeight: room)
            .padding(.horizontal, Spacing.xl)
            .frame(width: stage.width, height: stage.height)
            .offset(x: stage.minX, y: stage.minY)

        if let thrown {
            ThrownCard(direction: .right, distance: window.width) {
                if self.thrown?.id == thrown.id { self.thrown = nil }
            } content: {
                SettingsCard(section: thrown.section, deck: deck, key: key, isStudying: isStudying, room: thrown.size.height, start: thrown.scrolled)
                    // What's typed in the copy isn't being typed.
                    .transformPreference(IsTypingSetting.self) { $0 = false }
            }
            .id(thrown.id)
            .transition(.identity)
            .frame(width: thrown.size.width, height: thrown.size.height)
            .position(x: stage.midX + thrown.offset.width, y: stage.midY + thrown.offset.height)
        }
    }

    /// Follows the same moves as `cards`.
    @ViewBuilder private func silhouettes(_ deck: Deck, in stage: CGRect, window: CGSize) -> some View {
        silhouette(deck, cardSize)
            .offset(drag)
            .id(turn)
            .transition(.identity)
            .position(x: stage.midX, y: stage.midY)
        if let thrown {
            ThrownCard(direction: .right, distance: window.width, onFinish: {}) { silhouette(deck, thrown.size) }
                .id(thrown.id)
                .transition(.identity)
                .position(x: stage.midX + thrown.offset.width, y: stage.midY + thrown.offset.height)
        }
    }

    private func silhouette(_ deck: Deck, _ size: CGSize) -> some View {
        RoundedRectangle(cornerRadius: Radius.card).fill(CardPalette(deck.style, colorScheme).background).frame(width: size.width, height: size.height)
    }

    @ViewBuilder private func credit(_ deck: Deck, _ palette: StudyPalette, in stage: CGRect) -> some View {
        if let artwork = deck.painting, shownReveal > 0 {
            PaintingCredit(artwork: artwork, palette: palette)
                .environment(\.colorScheme, palette.sheetScheme)
                .frame(maxWidth: max(120, (stage.width - Self.dockAllowance) / 2), alignment: .leading)
                .padding(Spacing.md)
                .frame(width: stage.width, height: stage.height, alignment: .bottomLeading)
                .offset(x: stage.minX, y: stage.minY)
                .opacity(isFocused ? 0 : 1)
        }
    }

    /// The painting follows the card as it's dragged, then both spring back.
    private func moveCard(in stage: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .updating($isHeld) { _, isHeld, _ in isHeld = true }
            .onChanged { value in
                isDragging = true
                let limit = CGSize(width: max(120, stage.width * 0.45), height: max(120, stage.height * 0.45))
                drag = CGSize(
                    width: min(limit.width, max(-limit.width, value.translation.width)),
                    height: min(limit.height, max(-limit.height, value.translation.height))
                )
            }
            .onEnded { _ in letGo() }
    }

    private func letGo() {
        isDragging = false
        withAnimation(reduceMotion ? .easeOut(duration: 0.18) : .interpolatingSpring(stiffness: 260, damping: 14)) { drag = .zero }
    }

    // MARK: Controls

    private func controls(_ deck: Deck, _ palette: StudyPalette, stage: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            if isFocused {
                exitFocusButton(palette)
                    .environment(\.colorScheme, palette.sheetScheme)
                    .opacity(isPointerNearTop || isVoiceOverOn ? 1 : 0)
                    .animation(Motion.settle(0.2), value: isPointerNearTop)
                    .padding(.trailing, Spacing.md)
                    .frame(width: stage.width, height: TitleBar.height, alignment: .trailing)
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.2)), removal: .opacity.animation(Motion.state)
                    ))
            } else {
                list(deck, palette)
                    .frame(width: Self.panelWidth)
                    .transition(.offset(x: -Self.panelWidth))
                if isInspectorShown { inspector(deck, palette, stage: stage) }
                stageControls(palette)
                    .environment(\.colorScheme, palette.sheetScheme)
                    .padding(Self.stageInset)
                    .frame(width: stage.width)
                    .offset(x: stage.minX, y: stage.minY)
                    .transition(.offset(y: -72))
            }

            Button(action: next) {
                Text("Next").textStyle(.labelLarge.face(deck.style.typeface ?? .cardDefault))
            }
            .buttonStyle(DockButtonStyle(padding: Spacing.lg, hoverLight: palette.hoverLight))
            .foregroundStyle(palette.text)
            .modifier(DockGlass(tint: palette.control))
            .environment(\.colorScheme, palette.sheetScheme)
            .padding(.bottom, 20)
            .frame(width: stage.width, height: stage.height, alignment: .bottom)
            .offset(x: stage.minX, y: stage.minY)
        }
    }

    /// The sections, in the place of the study queue. They stay in order, so each is always in the same place.
    private func list(_ deck: Deck, _ palette: StudyPalette) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                HStack {
                    Text("Settings").accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(counted(SettingsSection.allCases.count, "card"))
                }
                .textStyle(.label)
                .foregroundStyle(palette.text.opacity(0.8))
                VStack(spacing: QueueSlots.spacing) {
                    ForEach(SettingsSection.allCases) { row($0, deck, palette) }
                }
            }
            .padding(.horizontal, Spacing.panel)
            .padding(.top, Spacing.sm)
            .padding(.bottom, Spacing.panel)
        }
        .scrollIndicators(.never)
        .topBar {
            Button(action: close) { AppTitle(hoverLight: palette.hoverLight) }
                .buttonStyle(.plain)
                .foregroundStyle(palette.text)
                .help("Close the settings")
                .padding(.leading, hasTrafficLights ? TitleBar.contentInset : Spacing.panel)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ section: SettingsSection, _ deck: Deck, _ palette: StudyPalette) -> some View {
        let isActive = section == self.section, shape = RoundedRectangle(cornerRadius: Radius.tile)
        return Button { withAnimation(Motion.flip(reduced: false)) { select(section) } } label: {
            QueueRowText(card: section.card, deckTitle: deck.title, palette: palette, progress: shownReveal)
                .lightsUp(in: shape, palette.hoverLight)
                .background(palette.row(isActive: isActive), in: shape)
                .overlay(shape.strokeBorder(palette.rowBorder(isActive: isActive)))
                .shadow(color: .black.opacity(isActive ? 0.06 : 0), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func inspector(_ deck: Deck, _ palette: StudyPalette, stage: CGRect) -> some View {
        InspectorPanel(
            card: section.card, deck: deck, palette: palette,
            pickerRoom: stage.height - Self.stageInset - Self.inspectorDrop - Self.dockHeight,
            toggle: inspectorButton,
            choosePainting: { isChoosingPainting = true },
            deleteCard: nil,
            reveal: Binding { shownReveal } set: { reveal = $0 },
            isHistoryShown: false, preview: nil, previewFrames: [], showHistory: { _ in }, selectVersion: { _ in },
            close: { withAnimation(Motion.state) { isInspectorShown = false } }
        )
        .padding(Self.stageInset)
        .padding(.top, Self.inspectorDrop)
        .frame(width: stage.width, height: stage.height, alignment: .topTrailing)
        .offset(x: stage.minX, y: stage.minY)
        .transition(.opacity)
    }

    private func stageControls(_ palette: StudyPalette) -> some View {
        HStack {
            Button(action: close) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .glassCircle(TitleBar.controlHeight, tint: palette.control, hoverLight: palette.hoverLight)
            }
            .help("Close the settings")
            .accessibilityLabel("Close settings")
            Spacer(minLength: Spacing.md)
            HStack(spacing: 0) {
                Button { focus(true) } label: { icon("viewfinder", shortcut: "⌘.", palette) }
                    .help("Enter focus mode")
                    .accessibilityLabel("Enter focus mode")
                if section.isEditable {
                    Button { edit(!isEditing) } label: { icon("pencil", shortcut: isEditing ? "esc" : "⌘E", palette, isSelected: isEditing) }
                        .accessibilityAddTraits(isEditing ? .isSelected : [])
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { editButton = $0 }
                        .help(isEditing ? "Finish editing" : "Edit card")
                        .accessibilityLabel(isEditing ? "Finish editing" : "Edit card")
                }
                Button { withAnimation(Motion.state) { isInspectorShown.toggle() } } label: {
                    icon("slider.horizontal.3", palette, isSelected: isInspectorShown)
                }
                .accessibilityAddTraits(isInspectorShown ? .isSelected : [])
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { inspectorButton = $0 }
                .help(isInspectorShown ? "Hide inspector" : "Show inspector")
                .accessibilityLabel(isInspectorShown ? "Hide inspector" : "Show inspector")
            }
            .glassEffect(.regular.tint(palette.control).interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.text)
    }

    private func icon(_ symbol: String, shortcut: String? = nil, _ palette: StudyPalette, isSelected: Bool = false) -> some View {
        ShortcutLabel(shortcut: shortcut, color: palette.muted) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: 46, height: TitleBar.controlHeight)
        }
        .lightsUp(in: .capsule, palette.hoverLight, inset: 3)
        .background { if isSelected { Capsule().fill(palette.controlSelected).padding(3) } }
        .contentShape(.rect)
    }

    private func exitFocusButton(_ palette: StudyPalette) -> some View {
        Button { focus(false) } label: {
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

    // MARK: Actions

    private func focus(_ isFocused: Bool) {
        withAnimation(.smooth(duration: 0.35)) {
            self.isFocused = isFocused
            if isFocused { isInspectorShown = false }
        }
    }

    /// What's written is saved as it's typed, so finishing only draws it again.
    private func edit(_ isEditing: Bool) { self.isEditing = isEditing && section.isEditable }

    /// The same card stays on the stage, with something else on it, as when one is chosen in the study queue.
    private func select(_ section: SettingsSection) {
        stopTyping()
        scrolled = 0
        self.section = section
    }

    /// Throws the card off to the right, and the next one settles in its place.
    private func next() {
        stopTyping()
        thrown = Toss(section: section, offset: drag, size: cardSize, scrolled: scrolled)
        (drag, isDragging, scrolled) = (.zero, false, 0)
        withAnimation(Motion.queue) {
            section = section.next
            turn += 1
        }
    }

    /// Whatever is typed on a card is kept as it leaves.
    private func stopTyping() {
        if isTyping { NSApp.keyWindow?.makeFirstResponder(nil) }
        edit(false)
    }
}
