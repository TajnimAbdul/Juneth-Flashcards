import SwiftUI
import UniformTypeIdentifiers

/// The tutor's chat: a solid sheet in a ring of glass, that floats in the bottom right corner.
struct TutorPanel: View {
    let tutor: Tutor
    let look: ChatLook
    /// True while the learner writes, when keys are letters and not shortcuts.
    @Binding var isWriting: Bool
    /// The card in front of the learner, or `nil` on the home screen.
    let card: Card.ID?
    /// Whether the learner has seen a card's answer. `nil` while they aren't studying.
    let hasSeenAnswer: ((Card.ID) -> Bool)?
    let openSettings: () -> Void
    let close: () -> Void
    /// What the card on the stage does to the chat, on the study screen.
    let knock: ChatKnock
    /// The colours that the letters of the answer to a right one take in the air.
    let hopColors: [RGB]

    @State private var slide: ChatSlide
    /// The equation that's open in the box.
    @State private var equations = ChatEquation()
    private let isUsageShown: Bool

    init(
        tutor: Tutor, look: ChatLook, isWriting: Binding<Bool>, card: Card.ID? = nil, hasSeenAnswer: ((Card.ID) -> Bool)? = nil, openSettings: @escaping () -> Void,
        close: @escaping () -> Void, knock: ChatKnock = ChatKnock(), hopColors: [RGB] = [],
        isListShown: Bool = false, isUsageShown: Bool = false
    ) {
        (self.tutor, self.look, _isWriting, self.card, self.hasSeenAnswer) = (tutor, look, isWriting, card, hasSeenAnswer)
        (self.openSettings, self.close, self.knock) = (openSettings, close, knock)
        (self.hopColors, self.isUsageShown) = (hopColors, isUsageShown)
        _slide = State(initialValue: ChatSlide(isListShown: isListShown))
    }

    static let idealWidth: CGFloat = 540
    static let margin: CGFloat = 16

    /// The chat, and for as long as it's on its way out, the one that was there before a new one.
    private var pages: [ChatSlide.Leaving] { [slide.leaving, .init(turn: slide.turn, conversation: tutor.conversation)].compactMap(\.self) }

    var body: some View {
        GeometryReader { panel in
            ZStack {
                ForEach(pages, id: \.turn) { page in
                    let isLeaving = page.turn != slide.turn, isAway = isLeaving || slide.isListShown
                    ChatPage(
                        tutor: tutor, conversation: page.conversation, look: look, isWriting: isLeaving ? .constant(false) : $isWriting, card: card, hasSeenAnswer: hasSeenAnswer,
                        openSettings: openSettings, close: close, knock: knock, hopColors: hopColors, showList: { slide.showList(true) }, startNew: { slide.startNew(tutor) },
                        equations: equations, isUsageShown: isUsageShown
                    )
                    // Stays where it is, out of sight, so it's scrolled to the same place when it's back.
                    .modifier(ChatPlace(slide: slide, page: .chat(turn: page.turn), width: panel.size.width))
                    .allowsHitTesting(!isAway)
                    // Hiding it with `false` would bring out what's hidden in it.
                    .accessibilityHidden(true, isEnabled: isAway)
                    .transition(.identity)
                }
                ZStack {
                    if slide.hasList {
                        ChatList(tutor: tutor, look: look, back: { slide.showList(false) }, close: close) { chat in
                            tutor.show(chat)
                            slide.showList(false)
                        }
                        .transition(.identity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .modifier(ChatPlace(slide: slide, page: .list, width: panel.size.width))
                .allowsHitTesting(slide.isListShown)
                .accessibilityHidden(true, isEnabled: !slide.isListShown)
            }
        }
        .slidesSideways(slide)
        .modifier(TutorGlass(look: look, bulge: knock.bulge))
        .overlay { equationPanel }
        // Keeps drags from reaching a card underneath.
        .gesture(DragGesture(minimumDistance: 0), including: .gesture)
        .environment(\.colorScheme, look.scheme)
        .foregroundStyle(look.text)
        .onChange(of: slide.turn) { slide.pass() }
        .onDisappear { equations.close() }
        .onChange(of: slide.isListShown) {
            guard slide.isListShown else { return }
            _ = tutor.closePopup()
            isWriting = false
        }
        // Its question is in the box, which the list would hide.
        .onChange(of: knock.hits) { closeList() }
        .onChange(of: tutor.conversation.id) { closeList() }
        .task(id: tutor.hasClaude) { await tutor.learnModels() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tutor")
    }

    /// Where the LaTeX of an equation in the box is written. It's over the whole panel and not in a page, as
    /// those are cut off at the edge, and the field in it would lose the keyboard.
    private var equationPanel: some View {
        GeometryReader { panel in
            if let open = equations.open {
                let origin = panel.frame(in: .global).origin
                EquationPanel(
                    latex: open.latex, place: open.anchor.offsetBy(dx: -origin.x, dy: -origin.y), palette: look.palette, window: panel.size,
                    write: equations.write, close: { equations.close(isBefore: $0) }
                )
                .id(open.id)
            }
        }
    }

    private func closeList() { if slide.isListShown { slide.showList(false) } }
}

/// One chat, with its title over it and the box to write in.
private struct ChatPage: View {
    let tutor: Tutor
    let conversation: Conversation
    let look: ChatLook
    @Binding var isWriting: Bool
    let card: Card.ID?
    let hasSeenAnswer: ((Card.ID) -> Bool)?
    let openSettings: () -> Void
    let close: () -> Void
    let knock: ChatKnock
    let hopColors: [RGB]
    let showList: () -> Void
    let startNew: () -> Void
    let equations: ChatEquation

    /// What's selected in one of the answers.
    @State private var selection: Selection?
    @State private var isChoosingPicture = false
    /// The room that the box to write in takes at the bottom, over the messages.
    @State private var composerHeight: CGFloat = 0
    /// The same with the usage over it.
    @State private var bottomHeight: CGFloat = 0
    @State private var isUsageShown: Bool
    @State private var openUsage = OpenUsage()
    @State private var commands = ChatCommands()
    /// The message that's on its way from the box to its place.
    @State private var launch: ChatLaunch?
    /// How many have been sent like that.
    @State private var sent = 0
    @State private var places = ChatPlaces()
    /// The letters that hop, and the right answer they're for.
    @State private var hop: (answer: TutorChat.Message.ID, letters: LetterHop)?
    /// How each answer is thought about.
    @State private var styles = ThinkingStyles()
    /// What becomes of that as the answer comes, and the message it's an answer to.
    @State private var spread: (message: TutorChat.Message.ID, paint: PaintSpread)?
    /// Seeing a right answer without giving one is only for trying it out, so its button is hidden until the Control key is held.
    @State private var isControlHeld = false
    /// When the learner last chose between two cards.
    @State private var settledAt = Date.distantPast

    private struct Selection: Equatable {
        let message: TutorChat.Message.ID
        let text: String
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the learner chose for new chats.
    @AppStorage private var model: TutorModel?

    init(
        tutor: Tutor, conversation: Conversation, look: ChatLook, isWriting: Binding<Bool>, card: Card.ID?, hasSeenAnswer: ((Card.ID) -> Bool)?, openSettings: @escaping () -> Void,
        close: @escaping () -> Void, knock: ChatKnock, hopColors: [RGB], showList: @escaping () -> Void, startNew: @escaping () -> Void, equations: ChatEquation, isUsageShown: Bool
    ) {
        (self.tutor, self.conversation, self.look, _isWriting, self.card, self.hasSeenAnswer) = (tutor, conversation, look, isWriting, card, hasSeenAnswer)
        (self.openSettings, self.close, self.knock, self.hopColors) = (openSettings, close, knock, hopColors)
        (self.showList, self.startNew, self.equations) = (showList, startNew, equations)
        _isUsageShown = State(initialValue: isUsageShown)
        _model = AppStorage(TutorModel.storageKey, store: tutor.settings)
    }

    private var canWrite: Bool { tutor.canCarryOn(conversation.chat) }
    /// How much of the messages is under glass.
    private var covered: CGFloat { !canWrite ? 0 : isUsageShown || conversation.undoQuestion != nil ? max(bottomHeight, composerHeight) : composerHeight }

    var body: some View {
        VStack(spacing: 0) {
            header
            messages.overlay(alignment: .bottom) { if canWrite { bottom } }
            if !canWrite { earlierNote }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlayPreferenceValue(DotsPlace.self) { usageCard($0) }
        // Changed in the settings, which are over the chat.
        .onChange(of: TutorModel.chosen(model, from: tutor.models)) { conversation.catchUp() }
        .onChange(of: Start(chat: conversation.id, isWritten: !conversation.reply.isEmpty)) { old, new in
            if new.isWritten, !old.isWritten, new.chat == old.chat { spreadPaint() }
        }
        // Another chat may have had one before.
        .onChange(of: Praise(chat: conversation.id, message: conversation.rightAnswer)) { old, new in
            if let message = new.message, new.chat == old.chat { praise(message) }
        }
        .onChange(of: conversation.id) {
            selection = nil
            launch = nil
            (hop, spread) = (nil, nil)
            commands.close()
            equations.close()
            openUsage.message = nil
        }
        .fileImporter(isPresented: $isChoosingPicture, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            add((try? result.get() ?? [])?.compactMap { url in
                let isOpen = url.startAccessingSecurityScopedResource()
                defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
                return try? Data(contentsOf: url)
            } ?? [])
        }
        .onAppear { tutor.closePopup = { [commands, equations, openUsage, tutor] in Self.closePopup(commands, equations, openUsage, tutor.conversation) } }
        .onAppear(perform: PaintBrush.prepare)
        .onModifierKeysChanged(mask: .control) { _, keys in isControlHeld = keys.contains(.control) }
    }

    private var lastSaid: TutorChat.Message? { conversation.chat.messages.last { $0.sender == .you } }

    private struct Start: Equatable {
        let chat: TutorChat.ID
        let isWritten: Bool
    }

    /// What was drawn while the tutor was thinking becomes the first line of what it says.
    private func spreadPaint() {
        guard !reduceMotion, let message = conversation.chat.messages.last?.id else { return }
        let paint = PaintSpread(styles.style(for: message), start: CACurrentMediaTime(), colors: look.shades.map(\.nsColor))
        spread = (message, paint)
        Task {
            try? await Task.sleep(for: .seconds(PaintSpread.duration + 0.3))
            if spread?.paint === paint { spread = nil }
        }
    }

    /// Whether this is the tutor's answer to a message. `nil` is the one that's being written.
    private func isAnswer(_ id: TutorChat.Message.ID?, to message: TutorChat.Message.ID) -> Bool {
        let messages = conversation.chat.messages
        guard let id else { return messages.last?.id == message }
        guard let place = messages.firstIndex(where: { $0.id == message }) else { return false }
        return messages.indices.contains(place + 1) && messages[place + 1].id == id
    }

    private struct Praise: Equatable {
        let chat: TutorChat.ID
        let message: TutorChat.Message.ID?
    }

    /// Has the tutor's answer to it hop, also what's still to be written.
    private func praise(_ message: TutorChat.Message.ID) {
        guard !reduceMotion else { return }
        hop = (message, LetterHop(colors: LetterHop.readable(hopColors, on: look.sheet).map(\.nsColor)))
    }

    /// Closes the `/` menu, an equation or an answer's usage, if one is open. If not, a message that's being changed is left as it was.
    private static func closePopup(_ commands: ChatCommands, _ equations: ChatEquation, _ usage: OpenUsage, _ conversation: Conversation) -> Bool {
        var isOpen = commands.isOpen || equations.open != nil || usage.message != nil
        usage.message = nil
        commands.close()
        equations.close()
        if !isOpen, conversation.editing != nil {
            if conversation.undoQuestion != nil { conversation.cancelUndoQuestion() } else { conversation.cancelEditing() }
            isOpen = true
        }
        return isOpen
    }

    private var chatModel: TutorModel { conversation.model }

    // MARK: Top

    private var header: some View {
        PanelHeader(look: look, room: isNewShown ? 68 : 38) {
            // It can have equations in it.
            if let card = named(conversation.chat) { CardTitle(card: card, style: .label.face(look.typeface)) } else { Text(title).textStyle(.label.face(look.typeface)) }
        } leading: {
            HeaderIcon(symbol: "line.3.horizontal", name: "Earlier chats", look: look, action: showList)
        } trailing: {
            if isNewShown { HeaderIcon(symbol: "square.and.pencil", name: "New chat", look: look, action: startNew) }
            HeaderIcon(symbol: "arrow.down.right.and.arrow.up.left", name: "Close", look: look, action: close)
        }
    }

    private var title: String {
        let title = tutor.title(of: conversation.chat)
        return title.isEmpty ? "Tutor" : title
    }

    /// The card that a chat is called after, as its title can have equations in it.
    private func named(_ chat: TutorChat) -> Card? { chat.messages.isEmpty ? nil : chat.home.card.flatMap(tutor.store.card) }

    private var isNewShown: Bool { conversation.chat.cardID == nil && !conversation.chat.messages.isEmpty }

    // MARK: Messages

    private var messages: some View {
        // Further up, they all move as one.
        let recent = Array(conversation.chat.messages.suffix(6).map(\.id).reversed())
        return ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                if conversation.chat.messages.isEmpty { TutorWelcome(tutor: tutor, look: look, hasSeenAnswer: conversation.chat.cardID.flatMap { hasSeenAnswer?($0) } ?? false, openSettings: openSettings, ask: ask) }
                ForEach(conversation.chat.messages) { message in
                    MessageFrame(alignment: message.sender == .you ? .trailing : .leading) {
                        switch message.sender {
                        case .you: LearnersMessage(message: message, look: look, launch: message.id == launch?.message ? launch : nil)
                        case .tutor:
                            if !message.notes.isEmpty { DoneList(notes: message.notes, look: look) }
                            if !message.text.isEmpty { answer(message.text, id: message.id) }
                            if !message.plan.isEmpty {
                                let isOpen = message.id == conversation.chat.messages.last?.id && !conversation.isAnswering && tutor.canCarryOn(conversation.chat)
                                PlanBox(plan: message.plan, look: look, agree: isOpen ? { ask("Make them") } : nil)
                            }
                            if !message.sources.isEmpty || message.suggestions != nil { SourceList(message: message, look: look) }
                            duplicates(of: message.id)
                        }
                    } actions: { isHovered in
                        switch message.sender {
                        case .you: messageActions(message).comesOut(isHovered)
                        case .tutor: answerActions(message, isHovered: isHovered)
                        }
                    }
                    .opacity(isGoing(message) ? 0.35 : 1)
                    .animation(Motion.state, value: conversation.editing)
                    .pushed(by: launch, sent: sent, order: recent.firstIndex(of: message.id) ?? recent.count)
                    // Over what comes after it, which it passes on its way.
                    .zIndex(message.id == launch?.message ? 1 : 0)
                }
                // What's being written, and what the learner has to decide on, always comes last.
                duplicates(of: nil)
                if !conversation.notes.isEmpty { DoneList(notes: conversation.notes, look: look) }
                // Its links haven't been checked yet.
                if !conversation.reply.isEmpty { said(conversation.reply, id: nil) { _ in } }
                if !conversation.plan.isEmpty { PlanBox(plan: conversation.plan, look: look, agree: nil) }
                if let question = conversation.question { DeleteQuestion(question: question, look: look) { conversation.decide($0) } }
                switch conversation.state {
                case .thinking: if conversation.question == nil { ThinkingMark(look: look, chosen: styles.style(for: conversation.chat.messages.last?.id), activity: conversation.activity).fadesIn(after: launch) }
                case .failed(let problem): failure(problem).fadesIn(after: launch)
                case .idle, .writing: EmptyView()
                }
                if conversation.isAnswering { Color.clear.frame(height: MessageRow.room) }
            }
            .coordinateSpace(.named(chatSpace))
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { [places] in places.top = $0 }
            .padding(.horizontal, TutorPanel.margin)
            .padding(.top, Spacing.sm)
            .padding(.bottom, Spacing.md + covered)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentMargins(.bottom, covered, for: .scrollIndicators)
        // Stays at the end as an answer is written, until the learner scrolls away.
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .defaultScrollAnchor(.top, for: .alignment)
        .scrollIndicators(.automatic)
        // It would be left behind.
        .onScrollPhaseChange { _, phase in if phase == .interacting { show(usageOf: nil) } }
        .mask(alignment: .top) {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 12)
                Color.black
                // They show through the top of the glass, and are gone before its lower edge.
                if canWrite {
                    LinearGradient(stops: [.init(color: .black, location: 0.2), .init(color: .clear, location: 0.8)], startPoint: .top, endPoint: .bottom)
                        .frame(height: composerHeight)
                    Color.clear.frame(height: covered - composerHeight)
                }
            }
        }
        .id(conversation.id)
    }

    /// Whether it's gone once the message that's being changed is sent.
    private func isGoing(_ message: TutorChat.Message) -> Bool {
        let messages = conversation.chat.messages
        guard let changed = messages.firstIndex(where: { $0.id == conversation.editing }), let place = messages.firstIndex(where: { $0.id == message.id }) else { return false }
        return place > changed
    }

    /// What's under something that the learner said.
    @ViewBuilder private func messageActions(_ message: TutorChat.Message) -> some View {
        MessageTime(date: message.date, look: look)
        CopyButton(name: "Copy message", look: look) { tutor.copy(message) }
        if conversation.canEdit(message) {
            MessageButton(symbol: "pencil", name: "Edit message", look: look, isOn: conversation.editing == message.id) {
                withAnimation(Motion.state) { conversation.edit(message.id) }
                isWriting = true
                Announcement.post("Editing your message. Everything after it will be gone once you send it.")
            }
        }
    }

    /// What's under an answer. The last one always has its buttons, and the others under the pointer.
    @ViewBuilder private func answerActions(_ message: TutorChat.Message, isHovered: Bool) -> some View {
        let isLast = message.id == conversation.chat.messages.last?.id, isOpen = openUsage.message == message.id
        if !message.text.isEmpty { CopyButton(name: "Copy answer", look: look) { tutor.copy(message) }.comesOut(isLast || isHovered || isOpen) }
        if isLast, conversation.canRegenerate {
            MessageButton(symbol: "arrow.uturn.down", name: "Write another answer", look: look, isMirrored: true) { conversation.regenerate(hasSeenAnswer: hasSeenAnswer) }
        }
        HStack(spacing: 2) {
            MessageTime(date: message.date, look: look)
            MessageButton(symbol: "ellipsis", name: "AI usage", look: look, isOn: isOpen) { show(usageOf: isOpen ? nil : message.id) }
                .anchorPreference(key: DotsPlace.self, value: .bounds) { isOpen ? $0 : nil }
        }
        .comesOut(isHovered || isOpen)
    }

    private func show(usageOf message: TutorChat.Message.ID?) { withAnimation(Motion.queue) { openUsage.message = message } }

    /// What one answer took, over its dots or under them, wherever there's room.
    private func usageCard(_ dots: Anchor<CGRect>?) -> some View {
        GeometryReader { page in
            if let dots, let message = conversation.chat.messages.first(where: { $0.id == openUsage.message }) {
                let place = page[dots], origin = page.frame(in: .global).origin, gap: CGFloat = 6
                let isOver = place.minY > page.size.height / 2
                let left = min(max(12, place.midX - AnswerUsageCard.width / 2), page.size.width - AnswerUsageCard.width - 12)
                AnswerUsageCard(usage: message.usage, name: tutor.name, look: look, settings: tutor.settings) {
                    show(usageOf: nil)
                    showUsage(true)
                }
                // The dots close it themselves.
                .onClickOutside(ignoring: [place.offsetBy(dx: origin.x, dy: origin.y)]) { show(usageOf: nil) }
                .transition(reduceMotion ? .opacity : .scale(scale: 0.94, anchor: isOver ? .bottom : .top).combined(with: .opacity))
                .frame(height: isOver ? max(0, place.minY - gap) : nil, alignment: .bottom)
                .offset(x: left, y: isOver ? 0 : place.maxY + gap)
            }
        }
    }

    /// The new cards from one answer that may be there already.
    @ViewBuilder private func duplicates(of message: TutorChat.Message.ID?) -> some View {
        ForEach(conversation.duplicates.filter { $0.message == message }) { pair in
            DuplicateBox(pair: pair, look: look) { isDeleted in
                // The next one moves up under the pointer, so the second click of a double-click would be for that.
                guard Date.now.timeIntervalSince(settledAt) > max(0.5, NSEvent.doubleClickInterval) else { return }
                settledAt = .now
                conversation.settle(duplicate: pair.id, deleting: isDeleted)
            }
        }
        if let message, conversation.beingCompared.contains(message) { ThinkingMark(look: look, chosen: styles.style(for: message), activity: "Looking for duplicates") }
    }

    private func answer(_ text: String, id: TutorChat.Message.ID) -> some View {
        said(text, id: id) { selected in
            if let selected { selection = Selection(message: id, text: selected) } else if selection?.message == id { selection = nil }
        }
    }

    /// - Parameter id: `nil` for what's still being written.
    private func said(_ text: String, id: TutorChat.Message.ID?, onSelect: @escaping (String?) -> Void) -> some View {
        let hop = hop.flatMap { isAnswer(id, to: $0.answer) ? $0.letters : nil }, paint = spread.flatMap { isAnswer(id, to: $0.message) ? $0.paint : nil }
        return ChatText(markdown: text, look: look, hasLinks: id != nil, hop: hop, paint: paint, onSelect: onSelect)
            .padding(.vertical, hop == nil ? 0 : -LetterHop.room)
            .painted(by: paint, look.shades)
    }

    private func failure(_ problem: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label(problem, systemImage: "exclamationmark.triangle")
                .textStyle(.bodySmall.face(look.typeface))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Spacing.sm) {
                switch conversation.offer {
                case .geminiForVideo:
                    if tutor.hasGemini { Button { conversation.askGemini() } label: { small("Use Gemini") } }
                    Button { conversation.tryAgain() } label: { small("Ask Claude anyway") }
                case .gemini:
                    Button { conversation.tryAgain() } label: { small("Try again") }
                    if tutor.hasGemini { Button { conversation.askGemini() } label: { small("Use Gemini") } }
                case nil:
                    Button { conversation.tryAgain() } label: { small("Try again") }
                }
                if problem.contains("settings") { Button(action: openSettings) { small("Open settings") } }
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(look.field, in: .rect(cornerRadius: Radius.field))
    }

    private func small(_ text: String) -> some View { ChatCapsule(text: text, look: look) }

    // MARK: Writing

    private var bottom: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if isUsageShown { UsagePanel(tutor: tutor, look: look) { showUsage(false) }.transition(.opacity) }
            if let question = conversation.undoQuestion {
                UndoBox(question: question, look: look) { send(undoing: $0) } cancel: {
                    withAnimation(Motion.state) { conversation.cancelUndoQuestion() }
                    isWriting = true
                }
                .transition(.opacity)
            }
            if isControlHeld, let lastSaid {
                let show = { praise(lastSaid.id) }
                Button(action: show) { floating("Right answer", "sparkles") }
                    .buttonStyle(.plain)
                    .overlay { ControlClick(action: show).accessibilityHidden(true) }
                    .transition(.opacity)
            }
            if let selection {
                Button {
                    conversation.draftQuote = selection.text
                    self.selection = nil
                    isWriting = true
                } label: {
                    floating("Ask about the selected part", "text.quote")
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
            composer
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [places] in places.box = $0 }
                // It gives as the message pushes off.
                .keyframeAnimator(initialValue: CGFloat.zero, trigger: sent) { box, squash in
                    box.scaleEffect(x: 1 + 0.014 * squash, y: 1 - 0.09 * squash, anchor: .bottom)
                } keyframes: { _ in
                    CubicKeyframe(1, duration: 0.08)
                    SpringKeyframe(0, duration: 0.55, spring: Spring(stiffness: 300, damping: 12))
                }
                .overlay(alignment: .topLeading) { commandMenu }
                .padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerHeight = $0 }
                // The blow gets to the box a moment after it's landed on the glass.
                .keyframeAnimator(initialValue: CGFloat.zero, trigger: knock.hits) { [reduceMotion] box, x in
                    box.offset(x: reduceMotion ? 0 : x)
                } keyframes: { _ in
                    LinearKeyframe(0, duration: 0.03)
                    CubicKeyframe(7, duration: 0.07)
                    SpringKeyframe(0, duration: 0.5, spring: Spring(stiffness: 320, damping: 12))
                }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomHeight = $0 }
        .padding(.horizontal, 12)
        .animation(Motion.state, value: selection)
        .animation(Motion.state, value: isControlHeld)
        .animation(Motion.state, value: conversation.undoQuestion)
    }

    /// A button over the box to write in.
    private func floating(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .textStyle(.label.face(look.typeface))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .lightsUp(in: .capsule, look.hoverLight)
            .modifier(FloatingGlass(shape: .capsule, look: look))
    }

    /// The editor's menu, on top of the box.
    @ViewBuilder
    private var commandMenu: some View {
        ZStack {
            if commands.isOpen {
                SlashMenuSheet(commands: commands.commands, selected: commands.selected, palette: look.palette, highlight: commands.highlight, choose: run, visibleRows: 10) {
                    switch $0 {
                    case .model(let model): ModelLogo(model: model, size: 13)
                    case .level(let level): LevelSymbol(level: level)
                    default: Image(systemName: $0.symbol ?? "")
                    }
                } name: { command in
                    HStack(spacing: 0) {
                        Text(name(of: command)).font(.system(size: 14)).foregroundStyle(look.text)
                        Spacer(minLength: 0)
                        if case .group = command {
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(look.muted).accessibilityHidden(true)
                        } else if command == .model(chatModel) || command == conversation.level.map(ChatCommand.level) || command == tutor.choice(for: card).map(ChatCommand.context) {
                            Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(look.muted).accessibilityLabel("In use")
                        }
                    }
                }
                .onClickOutside(ignoring: []) { commands.close() }
                .transition(SlashMenuView.transition(from: .bottom, isPlain: reduceMotion))
            }
        }
        .animation(.default, value: commands.isOpen)
        .alignmentGuide(.top) { $0[.bottom] + SlashMenuView.gap }
    }

    private func run(_ command: ChatCommand) {
        switch command {
        case .group(let group):
            let current: ChatCommand? = switch group {
            case .context: tutor.choice(for: card).map(ChatCommand.context)
            case .thinking: conversation.level.map(ChatCommand.level)
            case .anthropic, .google: .model(chatModel)
            }
            return commands.open(group, at: current)
        case .back: return _ = commands.goBack()
        default: commands.take()
        }
        switch command {
        case .usage: showUsage(true)
        case .file: isChoosingPicture = true
        case .context(let choice): attach(tutor.context(choice, for: card))
        case .model(let model): conversation.use(model)
        case .level(let level): conversation.think(level)
        case .write(let command): equations.field?.write(command)
        case .group, .back: break
        }
    }

    private func name(of command: ChatCommand) -> String {
        if case .model(let model) = command { tutor.name(of: model) } else { command.name }
    }

    private func showUsage(_ isShown: Bool) { withAnimation(Motion.queue) { isUsageShown = isShown } }

    private var composer: some View {
        @Bindable var conversation = conversation
        (commands.models, commands.levels, commands.contexts, commands.name) = (tutor.models, conversation.levels, tutor.choices(for: card), tutor.name)
        let shape = RoundedRectangle(cornerRadius: 20)
        return VStack(alignment: .leading, spacing: 10) {
            if tutor.name(of: conversation.chat) != nil || carriedTitle != nil || conversation.editing != nil {
                HStack(spacing: 6) {
                    if conversation.editing != nil {
                        chip("pencil", "Editing your message", help: "Sending it takes away everything after it", remove: "Cancel editing") {
                            withAnimation(Motion.state) { conversation.cancelEditing() }
                        } title: {
                            Text("Editing").textStyle(.labelSmall.face(look.typeface)).fixedSize()
                        }
                    }
                    contextChip
                    carriedChip
                }
            }
            if let quote = conversation.draftQuote {
                HStack(alignment: .top, spacing: Spacing.sm) {
                    QuoteBar(text: quote, look: look)
                    remove("Remove quote") { conversation.draftQuote = nil }
                }
            }
            if !conversation.draftPictures.isEmpty {
                HStack(spacing: Spacing.sm) {
                    ForEach(conversation.draftPictures, id: \.file) { picture in
                        ChatPicture(picture: picture, height: 52)
                            .overlay(alignment: .topTrailing) {
                                remove("Remove picture") { conversation.draftPictures.removeAll { $0.file == picture.file } }
                                    .background(look.back.color(0.85), in: .circle)
                                    .padding(2)
                            }
                    }
                }
            }
            Composer(text: $conversation.draft, look: look, isFocused: $isWriting, send: send, leave: { if !Self.closePopup(commands, equations, openUsage, conversation) { close() } }, addImages: add, commands: commands, run: run, equations: equations,
                     typed: conversation.typed, hopColors: LetterHop.readable(hopColors, on: look.sheet).map(\.nsColor))
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { _ in equations.field?.aimEquation() }
                .overlay(alignment: .topLeading) {
                    if conversation.draft.isEmpty, equations.open == nil {
                        Text(knock.offer ?? "Ask the tutor").font(Font(look.body.nsFont)).foregroundStyle(look.muted).padding(.top, 2).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, Spacing.xs)
            HStack(spacing: Spacing.sm) {
                Button { isChoosingPicture = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: Self.buttonSize, height: Self.buttonSize)
                        .lightsUp(in: .circle, look.hoverLight)
                        .background(look.field, in: .circle)
                }
                .buttonStyle(.plain)
                .help("Add a picture. You can also paste one.")
                .accessibilityLabel("Add a picture")
                modelButton
                levelButton
                Spacer(minLength: 0)
                sendButton
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 12)
        .padding(.bottom, 10)
        // A click anywhere on it starts writing. It's a button, as the panel lets no taps through.
        .background {
            Button { isWriting = true } label: { Color.clear.contentShape(shape) }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
        }
        .modifier(FloatingGlass(shape: shape, look: look))
    }

    /// What's attached, which is always shown. With nothing attached, there's no chip.
    @ViewBuilder private var contextChip: some View {
        if let name = tutor.name(of: conversation.chat) {
            chip(conversation.chat.context.symbol, "Context: \(name)", help: name, remove: "Remove context", action: { attach(.none) }) {
                // It can have equations in it.
                if let card = conversation.chat.cardID.flatMap(tutor.store.card) { CardTitle(card: card, style: .labelSmall.face(look.typeface)) } else { Text(name).textStyle(.labelSmall.face(look.typeface)) }
            }
        }
    }

    private var carriedTitle: String? {
        conversation.carried.flatMap { tutor.store.chats[$0] }.map { chat in chat.home.card.flatMap(tutor.store.card)?.plainTitle ?? tutor.title(of: chat) }
    }

    /// The chat that the learner comes from. It's gone once its summary has been sent.
    @ViewBuilder private var carriedChip: some View {
        if let title = carriedTitle {
            chip("text.bubble", "From the chat: \(title)", help: "A short summary of the chat \u{201C}\(title)\u{201D} goes along with your next message", remove: "Leave out the last chat") {
                withAnimation(Motion.state) { conversation.leaveCarried() }
            } title: {
                Text("From: \(title)").textStyle(.labelSmall.face(look.typeface))
            }
        }
    }

    private func chip(_ symbol: String, _ label: String, help: String, remove name: String, action: @escaping () -> Void, @ViewBuilder title: () -> some View) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(look.muted)
                Group(content: title).lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            remove(name, action: action)
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: 26)
        .background(look.field, in: .capsule)
        .overlay(Capsule().strokeBorder(look.border, lineWidth: 0.5).allowsHitTesting(false))
        .help(help)
        .transition(.opacity)
    }

    /// What the learner has typed stays in the box, also when this starts a new chat.
    private func attach(_ context: ChatContext) {
        withAnimation(Motion.state) { tutor.attach(context) }
        isWriting = true
        let context = tutor.name(of: conversation.chat).map { "Context: \($0)" } ?? "No context"
        Announcement.post(carriedTitle.map { "\(context). From the chat: \($0)" } ?? context)
    }

    private static let buttonSize: CGFloat = 28

    private var sendButton: some View {
        let isAnswering = conversation.isAnswering && conversation.editing == nil, isOn = isAnswering || conversation.canSend
        return Button { isAnswering ? conversation.stop() : send() } label: {
            Image(systemName: isAnswering ? "stop.fill" : "arrow.up")
                .font(.system(size: isAnswering ? 10 : 13, weight: .semibold))
                .foregroundStyle(isOn ? look.back.color() : look.muted)
                .frame(width: Self.buttonSize, height: Self.buttonSize)
                .lightsUp(in: .circle, look.back.color(0.2))
                .background(isOn ? look.text : look.field, in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .help(isAnswering ? "Stop" : "Send (⌘↩)")
        .accessibilityLabel(isAnswering ? "Stop answering" : "Send")
    }

    /// The model, and what the chat has cost. Both the model and the monthly limit are in the settings.
    private var modelButton: some View {
        let name = tutor.name(of: chatModel), cost = conversation.chat.cost
        return Button(action: openSettings) {
            Text(chatModel.isClaude ? "\(name) · Claude plan" : cost > 0 ? "\(name) · \(cost.dollarText)" : name)
                .textStyle(.labelSmall.face(look.typeface))
                .foregroundStyle(look.muted)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(height: Self.buttonSize)
                .lightsUp(in: .capsule, look.hoverLight)
                .background(look.field, in: .capsule)
        }
        .buttonStyle(.plain)
        .help("Write / to switch the model of this chat, or choose the one for new chats in the settings. " + (chatModel.isClaude
            ? "Claude's answers count towards the limits of your Claude plan."
            : "The cost is what this chat costs on Gemini's paid tier; on the free tier, it's free."))
    }

    /// How much the model thinks in this chat. It isn't there for one that has no levels.
    @ViewBuilder private var levelButton: some View {
        if let level = conversation.level {
            Menu {
                Picker("Thinking", selection: Binding { level } set: { conversation.think($0) }) {
                    ForEach(conversation.levels) { Text($0.name) }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 5) {
                    LevelSymbol(level: level).font(.system(size: 11, weight: .medium))
                    Text(level.name).textStyle(.labelSmall.face(look.typeface)).lineLimit(1)
                }
                .foregroundStyle(look.muted)
                .padding(.horizontal, 11)
                .frame(height: Self.buttonSize)
                .lightsUp(in: .capsule, look.hoverLight)
                .background(look.field, in: .capsule)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("How much the model thinks before it answers, in this chat. You can also write / to change it.")
            .accessibilityLabel("Thinking")
            .accessibilityValue(level.name)
        }
    }

    private func remove(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 18, height: 18).lightsUp(in: .circle, look.hoverLight)
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    private var earlierNote: some View {
        Text("From \(conversation.chat.lastOn.formatted(.dateTime.day().month(.wide).year())). A new day starts a new chat.")
            .textStyle(.labelSmall.face(look.typeface))
            .foregroundStyle(look.muted)
            .frame(maxWidth: .infinity)
            .padding(12)
    }

    private func send() { send(undoing: nil) }

    private func send(undoing: Bool?) {
        commands.close()
        equations.close()
        let last = conversation.chat.messages.last?.id, top = places.top
        conversation.send(undoing: undoing, hasSeenAnswer: hasSeenAnswer)
        if let question = conversation.undoQuestion {
            Announcement.post("Undo what the tutor did after this message? \(question.done.map(\.text).joined(separator: ", "))")
        }
        guard !reduceMotion, let message = conversation.chat.messages.last, message.id != last, message.sender == .you else { return }
        let launch = ChatLaunch(message: message.id, number: sent, box: places.box, top: top)
        (self.launch, sent) = (launch, sent + 1)
        // Or it would fly again whenever it's put on screen anew.
        Task {
            try? await Task.sleep(for: ChatLaunch.duration)
            if self.launch == launch { self.launch = nil }
        }
    }

    private func ask(_ question: String) {
        conversation.cancelEditing()
        conversation.draft = question
        send()
    }

    private func add(_ images: [Data]) {
        for picture in images.compactMap(tutor.store.pictures.add) where !conversation.draftPictures.contains(where: { $0.file == picture.file }) {
            conversation.draftPictures.append(picture)
        }
    }
}

/// The strip at the top of a page: its title in the middle, between its buttons.
private struct PanelHeader<Title: View, Leading: View, Trailing: View>: View {
    let look: ChatLook
    /// What the buttons on the fuller side take, which the title stays clear of on both.
    var room: CGFloat = 38
    @ViewBuilder let title: Title
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        ZStack {
            Group { title }
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(look.field, in: .capsule)
                .overlay(Capsule().strokeBorder(look.border))
                .padding(.horizontal, room)
            HStack(spacing: Spacing.xs) {
                leading
                Spacer(minLength: 0)
                trailing
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 54)
    }
}

private struct HeaderIcon: View {
    let symbol: String
    let name: String
    let look: ChatLook
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).frame(width: 30, height: 30).lightsUp(in: .circle, look.hoverLight)
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }
}

/// A solid sheet in a ring of clear glass, like the editor's menu.
private struct TutorGlass: ViewModifier {
    let look: ChatLook
    /// Where the card on the stage meets it.
    let bulge: GlassBulge

    private static let rim: CGFloat = 5

    func body(content: Content) -> some View {
        let sheet = RoundedRectangle(cornerRadius: Radius.card), glass = RoundedRectangle(cornerRadius: Radius.card + Self.rim)
        let bulgingSheet = BulgingRectangle(radius: Radius.card, bulge: bulge, top: Self.rim)
        content
            .clipShape(sheet)
            // Nothing is written as close to the edge as a dent goes.
            .background(look.sheet.color(), in: bulgingSheet)
            .overlay(bulgingSheet.strokeBorder(look.border.opacity(0.8), lineWidth: 0.5).allowsHitTesting(false))
            .padding(Self.rim)
            .contentShape(glass)
            // Behind the sheet and not around it, as what's written in is glass too.
            .background { Color.clear.glassEffect(.clear, in: BulgingRectangle(radius: Radius.card + Self.rim, bulge: bulge)) }
    }
}

/// Glass that floats over the messages, with a soft shadow around it.
struct FloatingGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let look: ChatLook

    func body(content: Content) -> some View {
        content
            // The wash keeps it as light as the panel, as the glass alone is greyer. Clear glass hides more of the text
            // under it than this does.
            .background(look.glass, in: shape)
            .glassEffect(.regular, in: shape)
            .overlay(shape.strokeBorder(look.border, lineWidth: 0.5).allowsHitTesting(false))
            .background {
                // Only around the glass, or it would darken what shows through.
                shape.fill(.black)
                    .shadow(color: .black.opacity(look.scheme == .dark ? 0.4 : 0.16), radius: 12, y: 4)
                    .overlay(shape.fill(.black).blendMode(.destinationOut))
                    .compositingGroup()
                    .allowsHitTesting(false)
            }
    }
}

// MARK: - Pieces

struct ChatCapsule: View {
    let text: String
    let look: ChatLook

    var body: some View {
        Text(text)
            .textStyle(.label.face(look.typeface))
            .foregroundStyle(look.text)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .lightsUp(in: .capsule, look.hoverLight)
            .background(look.ink.color(0.08), in: .capsule)
    }
}

/// More bars for more thinking.
private struct LevelSymbol: View {
    let level: ThinkingLevel

    var body: some View { Image(systemName: "cellularbars", variableValue: level.share).accessibilityHidden(true) }
}

private struct QuoteBar: View {
    let text: String
    let look: ChatLook

    var body: some View {
        Text(text)
            .textStyle(.bodySmall.face(look.typeface))
            .foregroundStyle(look.muted)
            .lineLimit(3)
            .padding(.leading, 10)
            .overlay(alignment: .leading) { Capsule().fill(look.border).frame(width: 2.5) }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Quote: \(text)")
    }
}

/// On the right, in a bubble. The tutor's answers have none.
private struct LearnersMessage: View {
    let message: TutorChat.Message
    let look: ChatLook
    /// Set while it's on its way from the box.
    let launch: ChatLaunch?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if let quote = message.quote { QuoteBar(text: quote, look: look).fixedSize(horizontal: false, vertical: true) }
            ForEach(message.pictures, id: \.file) { ChatPicture(picture: $0, height: 160) }
            if !message.text.isEmpty { ChatText(markdown: message.text, look: look, isSaid: true) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .modifier(LaunchedBubble(look: look, launch: launch))
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 40)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("You: \(message.text)")
        // What was undone as it was sent.
        if !message.notes.isEmpty { DoneList(notes: message.notes, look: look).padding(.leading, 40) }
    }
}

/// A picture in the chat, as big as fits.
private struct ChatPicture: View {
    let picture: Picture
    let height: CGFloat

    @Environment(\.pictures) private var pictures
    @State private var image: CGImage?

    var body: some View {
        let shape = picture.width > 0 && picture.height > 0 ? CGFloat(picture.width) / CGFloat(picture.height) : 1
        Group {
            if let image = image ?? pictures?.cached(picture) {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
            } else {
                Color.primary.opacity(0.06)
            }
        }
        .aspectRatio(shape, contentMode: .fit)
        .frame(maxHeight: height)
        .clipShape(.rect(cornerRadius: 8))
        .task { image = await pictures?.load(picture) }
        .accessibilityLabel("Picture")
    }
}

/// What the tutor did in the app.
private struct DoneList: View {
    let notes: [TutorChat.Note]
    let look: ChatLook

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                    Image(systemName: note.symbol).font(.system(size: 11, weight: .semibold)).frame(width: 14)
                    Text(note.text).textStyle(.labelSmall.face(look.typeface)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .foregroundStyle(look.muted)
        .accessibilityElement(children: .combine)
    }
}

/// Before a changed message goes out, as going back in the chat doesn't undo what the tutor did.
private struct UndoBox: View {
    let question: Conversation.UndoQuestion
    let look: ChatLook
    /// Sends it, and undoes what was done or not.
    let send: (Bool) -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Undo what the tutor did after this message?").textStyle(.labelLarge.face(look.typeface))
            DoneList(notes: question.done, look: look)
            Text("Cards it made go to Recently deleted. What you've changed or rated since stays as it is.")
                .textStyle(.bodySmall.face(look.typeface))
                .foregroundStyle(look.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Spacing.sm) {
                Button { send(true) } label: {
                    Text("Undo and send")
                        .textStyle(.label.face(look.typeface))
                        .foregroundStyle(look.back.color())
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .lightsUp(in: .capsule, look.back.color(0.2))
                        .background(look.text, in: .capsule)
                }
                Button { send(false) } label: { ChatCapsule(text: "Keep and send", look: look) }
                Spacer(minLength: 0)
                Button(action: cancel) { ChatCapsule(text: "Cancel", look: look) }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(FloatingGlass(shape: .rect(cornerRadius: 20), look: look))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Undo what the tutor did?")
    }
}

/// Nothing is deleted before the learner has said yes.
private struct DeleteQuestion: View {
    let question: Conversation.Question
    let look: ChatLook
    let decide: (Bool) -> Void

    private static let mostShown = 6

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if question.things.count == 1 {
                Text("Delete \(question.things[0])?").textStyle(.labelLarge.face(look.typeface))
            } else {
                Text("Delete these?").textStyle(.labelLarge.face(look.typeface))
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(question.things.prefix(Self.mostShown).enumerated()), id: \.offset) { Text($1.prefix(1).uppercased() + $1.dropFirst()) }
                    if question.things.count > Self.mostShown { Text("And \(question.things.count - Self.mostShown) more") }
                }
                .textStyle(.bodySmall.face(look.typeface))
            }
            Text("You can restore \(question.things.count == 1 ? "it" : "them") from Recently deleted for \(BinnedItem.daysKept) days.").textStyle(.labelSmall.face(look.typeface)).foregroundStyle(look.muted)
            HStack(spacing: Spacing.sm) {
                Button { decide(true) } label: {
                    Text("Delete")
                        .textStyle(.label.face(look.typeface))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .lightsUp(in: .capsule, .white.opacity(0.18))
                        .background(Color.trash, in: .capsule)
                }
                Button { decide(false) } label: { ChatCapsule(text: "Keep", look: look) }
            }
            .buttonStyle(.plain)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(look.field, in: .rect(cornerRadius: Radius.field))
        .accessibilityElement(children: .contain)
    }
}

/// What an empty chat shows.
private struct TutorWelcome: View {
    let tutor: Tutor
    let look: ChatLook
    let hasSeenAnswer: Bool
    let openSettings: () -> Void
    let ask: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            if tutor.key.ending == nil, !tutor.conversation.model.isClaude {
                Text("The tutor needs a Gemini API key").textStyle(.title.face(look.typeface))
                Text("Google makes one for you in AI Studio, and there's a free tier. You have to be 18 or over. What you write, and the cards you ask about, are sent to Google.")
                    .textStyle(.bodySmall.face(look.typeface))
                    .foregroundStyle(look.muted)
                Button(action: openSettings) { ChatCapsule(text: "Open settings", look: look) }.buttonStyle(.plain)
            } else {
                Text(invitation)
                    .textStyle(.bodySmall.face(look.typeface))
                    .foregroundStyle(look.muted)
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    ForEach(suggestions, id: \.self) { text in
                        Button { ask(text) } label: { ChatCapsule(text: text, look: look) }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, Spacing.sm)
    }

    private var invitation: String {
        switch tutor.conversation.chat.context {
        case .card: "Ask about this card, or write a command."
        case .deck: "Ask about this deck, or write a command."
        case .none, .allDecks: "Ask anything, or make cards from a topic, a YouTube link or your Craft notes."
        }
    }

    private var suggestions: [String] {
        switch tutor.conversation.chat.context {
        case .card: hasSeenAnswer ? ["Explain the answer", "Show me an example"] : ["Give me a hint", "Explain what the question is asking"]
        case .deck: ["Quiz me on this deck", "What does this deck leave out?"]
        case .none, .allDecks: ["How is my studying going?"] + (tutor.craft.state == .connected ? ["Make cards from my Craft notes"] : [])
        }
    }
}

/// Every chat, latest first. It's to the left of the chat.
private struct ChatList: View {
    let tutor: Tutor
    let look: ChatLook
    let back: () -> Void
    let close: () -> Void
    let open: (TutorChat) -> Void

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(look: look) {
                Text("Earlier chats").textStyle(.label.face(look.typeface))
            } leading: {
                // Where the button that brought it in was, so a second click takes it away again.
                HeaderIcon(symbol: "chevron.right", name: "Back to the chat", look: look, action: back)
            } trailing: {
                HeaderIcon(symbol: "arrow.down.right.and.arrow.up.left", name: "Close", look: look, action: close)
            }
            list
        }
    }

    private var list: some View {
        let chats = tutor.store.chats.all
        return ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(chats) { chat in
                    Button { open(chat) } label: { row(chat) }
                        .buttonStyle(.plain)
                        .contextMenu { Button("Delete chat", role: .destructive) { tutor.delete(chat) } }
                }
            }
            .padding(.horizontal, Spacing.sm)
            .padding(.bottom, Spacing.sm)
        }
        .overlay {
            if chats.isEmpty { Text("No chats yet").textStyle(.body.face(look.typeface)).foregroundStyle(look.muted) }
        }
    }

    private func row(_ chat: TutorChat) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.field), title = tutor.title(of: chat)
        return VStack(alignment: .leading, spacing: 2) {
            Group {
                if let card = chat.home.card.flatMap(tutor.store.card) { CardTitle(card: card, style: .labelLarge.face(look.typeface)) } else { Text(title.isEmpty ? "Chat" : title).textStyle(.labelLarge.face(look.typeface)) }
            }
            .lineLimit(1)
            HStack(spacing: 0) {
                Text(chat.lastOn, format: .relative(presentation: .named)).lineLimit(1)
                if TutorModel.named(chat.model)?.isClaude == true {
                    Text(" · Claude plan")
                } else if chat.cost > 0 {
                    Text(" · \(chat.cost.dollarText)")
                }
            }
            .textStyle(.labelSmall.face(look.typeface))
            .foregroundStyle(look.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.sm)
        .padding(.vertical, 6)
        .lightsUp(in: shape, look.hoverLight)
        .background(look.ink.color(chat.id == tutor.conversation.id ? 0.08 : 0), in: shape)
        .accessibilityElement(children: .combine)
    }
}

/// Takes clicks with the Control key held, which macOS makes right-clicks, so a button ignores them.
private struct ControlClick: NSViewRepresentable {
    let action: () -> Void

    final class Catcher: NSView {
        var action: () -> Void = {}

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { action() }
        override func rightMouseDown(with event: NSEvent) { action() }
    }

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.action = action }
}
