import SwiftUI
import UniformTypeIdentifiers

/// The tutor's chat: a sheet of frosted glass that floats in the bottom right corner.
struct TutorPanel: View {
    let tutor: Tutor
    let look: ChatLook
    /// True while the learner writes, when keys are letters and not shortcuts.
    @Binding var isWriting: Bool
    /// Whether the learner has seen the answer of the card they're on.
    let hasSeenAnswer: () -> Bool
    let openSettings: () -> Void
    let close: () -> Void

    @State var isListShown = false
    /// What's selected in one of the answers.
    @State private var selection: Selection?
    @State private var isChoosingPicture = false

    private struct Selection: Equatable {
        let message: TutorChat.Message.ID
        let text: String
    }

    static let idealWidth: CGFloat = 420
    static let margin: CGFloat = 16

    private var conversation: Conversation { tutor.conversation }

    var body: some View {
        VStack(spacing: 0) {
            header
            if isListShown {
                ChatList(tutor: tutor, look: look) { chat in
                    tutor.show(chat)
                    withAnimation(Motion.queue) { isListShown = false }
                }
                .transition(.opacity)
            } else {
                messages.transition(.opacity)
                if tutor.canCarryOn(conversation.chat) { bottom } else { earlierNote }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(TutorGlass(look: look))
        // Keeps drags from reaching a card underneath.
        .gesture(DragGesture(minimumDistance: 0), including: .gesture)
        .environment(\.colorScheme, look.scheme)
        .foregroundStyle(look.text)
        .onChange(of: conversation.id) {
            selection = nil
            isListShown = false
        }
        .fileImporter(isPresented: $isChoosingPicture, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            add((try? result.get() ?? [])?.compactMap { url in
                let isOpen = url.startAccessingSecurityScopedResource()
                defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
                return try? Data(contentsOf: url)
            } ?? [])
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tutor")
    }

    // MARK: Top

    private var header: some View {
        HStack(spacing: Spacing.xs) {
            VStack(alignment: .leading, spacing: 0) {
                Text(isListShown ? "Earlier chats" : "Tutor").textStyle(.title)
                if !isListShown, conversation.chat.cardID != nil || !conversation.chat.messages.isEmpty {
                    Text(conversation.chat.title).textStyle(.labelSmall).foregroundStyle(look.muted).lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Spacing.sm)
            if !isListShown, conversation.chat.cardID == nil, !conversation.chat.messages.isEmpty {
                icon("square.and.pencil", "New chat") { tutor.startNew() }
            }
            icon(isListShown ? "bubble.left" : "clock.arrow.circlepath", isListShown ? "Back to the chat" : "Earlier chats") {
                withAnimation(Motion.queue) { isListShown.toggle() }
            }
            icon("xmark", "Close", action: close)
        }
        .padding(.leading, Self.margin)
        .padding(.trailing, Spacing.sm)
        .frame(height: 52)
    }

    private func icon(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30).lightsUp(in: .circle, look.hoverLight)
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    // MARK: Messages

    private var messages: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                if conversation.chat.messages.isEmpty { TutorWelcome(tutor: tutor, look: look, hasSeenAnswer: hasSeenAnswer(), openSettings: openSettings, ask: ask) }
                ForEach(conversation.chat.messages) { message in
                    switch message.sender {
                    case .you: LearnersMessage(message: message, look: look)
                    case .tutor:
                        if !message.notes.isEmpty { DoneList(notes: message.notes, look: look) }
                        if !message.text.isEmpty { answer(message.text, id: message.id) }
                        if !message.plan.isEmpty {
                            let isOpen = message.id == conversation.chat.messages.last?.id && !conversation.isAnswering && tutor.canCarryOn(conversation.chat)
                            PlanBox(plan: message.plan, look: look, agree: isOpen ? { ask("Make them") } : nil)
                        }
                        if !message.sources.isEmpty || message.suggestions != nil { SourceList(message: message, look: look) }
                    }
                }
                if !conversation.notes.isEmpty { DoneList(notes: conversation.notes, look: look) }
                // Its links haven't been checked yet.
                if !conversation.reply.isEmpty { ChatText(markdown: conversation.reply, look: look, hasLinks: false) }
                if !conversation.plan.isEmpty { PlanBox(plan: conversation.plan, look: look, agree: nil) }
                if let question = conversation.question { DeleteQuestion(question: question, look: look) { conversation.decide($0) } }
                switch conversation.state {
                case .thinking: if conversation.question == nil { ThinkingDots(look: look, activity: conversation.activity) }
                case .failed(let problem): failure(problem)
                case .idle, .writing: EmptyView()
                }
                ForEach(conversation.duplicates, id: \.id) { pair in
                    DuplicateBox(new: pair.new, old: pair.old, look: look) { conversation.settle(duplicate: pair.id, deleting: $0) }
                }
                if conversation.isLookingForDuplicates { ThinkingDots(look: look, activity: "Looking for duplicates") }
            }
            .padding(.horizontal, Self.margin)
            .padding(.top, Spacing.xs)
            .padding(.bottom, Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Stays at the end as an answer is written, until the learner scrolls away.
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .defaultScrollAnchor(.top, for: .alignment)
        .scrollIndicators(.automatic)
        .mask(alignment: .top) {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8)
                Color.black
            }
        }
        .id(conversation.id)
    }

    private func answer(_ text: String, id: TutorChat.Message.ID) -> some View {
        ChatText(markdown: text, look: look) { selected in
            if let selected { selection = Selection(message: id, text: selected) } else if selection?.message == id { selection = nil }
        }
    }

    private func failure(_ problem: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label(problem, systemImage: "exclamationmark.triangle")
                .textStyle(.bodySmall)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Spacing.sm) {
                Button { conversation.tryAgain() } label: { small("Try again") }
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
            if let selection {
                Button {
                    conversation.draftQuote = selection.text
                    self.selection = nil
                    isWriting = true
                } label: {
                    Label("Ask about the selected part", systemImage: "text.quote")
                        .textStyle(.label)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .lightsUp(in: .capsule, look.hoverLight)
                        .background(look.field, in: .capsule)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
            composer
            caption
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .animation(Motion.state, value: selection)
    }

    private var composer: some View {
        @Bindable var conversation = conversation
        return VStack(alignment: .leading, spacing: Spacing.sm) {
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
            HStack(alignment: .bottom, spacing: Spacing.sm) {
                Button { isChoosingPicture = true } label: {
                    Image(systemName: "photo").font(.system(size: 14, weight: .medium)).foregroundStyle(look.muted).frame(width: 26, height: 26).lightsUp(in: .circle, look.hoverLight)
                }
                .buttonStyle(.plain)
                .help("Add a picture. You can also paste one.")
                .accessibilityLabel("Add a picture")

                Composer(text: $conversation.draft, look: look, isFocused: $isWriting, send: send, leave: close, addImages: add)
                    .overlay(alignment: .topLeading) {
                        if conversation.draft.isEmpty {
                            Text("Ask the tutor").font(Font(TextStyle.body.nsFont)).foregroundStyle(look.muted).padding(.top, 2).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .padding(.vertical, 2)

                sendButton
            }
        }
        .padding(.horizontal, Spacing.sm)
        .padding(.vertical, 7)
        .background(look.field, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(look.border.opacity(isWriting ? 1 : 0.6)))
    }

    private var sendButton: some View {
        let isAnswering = conversation.isAnswering, isOn = isAnswering || conversation.canSend
        return Button { isAnswering ? conversation.stop() : send() } label: {
            Image(systemName: isAnswering ? "stop.fill" : "arrow.up")
                .font(.system(size: isAnswering ? 10 : 13, weight: .bold))
                .foregroundStyle(look.back.color())
                .frame(width: 26, height: 26)
                .lightsUp(in: .circle, look.back.color(0.2))
                .background(look.text.opacity(isOn ? 1 : 0.3), in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .help(isAnswering ? "Stop" : "Send")
        .accessibilityLabel(isAnswering ? "Stop answering" : "Send")
    }

    private func remove(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 18, height: 18).lightsUp(in: .circle, look.hoverLight)
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    /// The model, and what the chat has cost.
    private var caption: some View {
        HStack(spacing: 0) {
            Text(TutorModel(rawValue: conversation.chat.model)?.name ?? "")
            if conversation.chat.cost > 0 { Text(" · \(conversation.chat.cost.dollarText)") }
        }
        .textStyle(.labelSmall)
        .foregroundStyle(look.muted)
        .padding(.leading, Spacing.sm)
        .help("What this chat costs on Gemini's paid tier. On the free tier, it's free.")
        .accessibilityElement(children: .combine)
    }

    private var earlierNote: some View {
        Text("From \(conversation.chat.lastOn.formatted(.dateTime.day().month(.wide).year())). A new day starts a new chat.")
            .textStyle(.labelSmall)
            .foregroundStyle(look.muted)
            .frame(maxWidth: .infinity)
            .padding(12)
    }

    private func send() { conversation.send(hasSeenAnswer: hasSeenAnswer()) }

    private func ask(_ question: String) {
        conversation.draft = question
        send()
    }

    private func add(_ images: [Data]) {
        for picture in images.compactMap(tutor.store.pictures.add) where !conversation.draftPictures.contains(where: { $0.file == picture.file }) {
            conversation.draftPictures.append(picture)
        }
    }
}

/// A sheet of frosted glass in a ring of clear glass, like the editor's menu.
private struct TutorGlass: ViewModifier {
    let look: ChatLook

    private static let rim: CGFloat = 5

    func body(content: Content) -> some View {
        let sheet = RoundedRectangle(cornerRadius: Radius.card), glass = RoundedRectangle(cornerRadius: Radius.card + Self.rim)
        content
            .background(look.sheet, in: sheet)
            .clipShape(sheet)
            .overlay(sheet.strokeBorder(look.border.opacity(0.8), lineWidth: 0.5))
            .glassEffect(.regular, in: sheet)
            .padding(Self.rim)
            .contentShape(glass)
            .glassEffect(.clear, in: glass)
    }
}

// MARK: - Pieces

struct ChatCapsule: View {
    let text: String
    let look: ChatLook

    var body: some View {
        Text(text)
            .textStyle(.label)
            .foregroundStyle(look.text)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .lightsUp(in: .capsule, look.hoverLight)
            .background(look.ink.color(0.08), in: .capsule)
    }
}

private struct QuoteBar: View {
    let text: String
    let look: ChatLook

    var body: some View {
        Text(text)
            .textStyle(.bodySmall)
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

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if let quote = message.quote { QuoteBar(text: quote, look: look).fixedSize(horizontal: false, vertical: true) }
            ForEach(message.pictures, id: \.file) { ChatPicture(picture: $0, height: 160) }
            if !message.text.isEmpty { Text(message.text).textStyle(.body).textSelection(.enabled) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(look.bubble, in: .rect(cornerRadius: Radius.tile))
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 40)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("You: \(message.text)")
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

private struct ThinkingDots: View {
    let look: ChatLook
    let activity: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Spacing.sm) {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
                HStack(spacing: 5) {
                    ForEach(0..<3) { index in
                        let phase = timeline.date.timeIntervalSinceReferenceDate * 1.4 - Double(index) * 0.18
                        Circle().fill(look.text).frame(width: 6, height: 6).opacity(reduceMotion ? 0.5 : 0.25 + 0.55 * pow(max(0, sin(phase * .pi)), 2))
                    }
                }
            }
            if let activity { Text(activity).textStyle(.bodySmall).foregroundStyle(look.muted) }
        }
        .frame(height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(activity ?? "The tutor is thinking")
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
                    Text(note.text).textStyle(.labelSmall).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .foregroundStyle(look.muted)
        .accessibilityElement(children: .combine)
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
                Text("Delete \(question.things[0])?").textStyle(.labelLarge)
            } else {
                Text("Delete these?").textStyle(.labelLarge)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(question.things.prefix(Self.mostShown).enumerated()), id: \.offset) { Text($1.prefix(1).uppercased() + $1.dropFirst()) }
                    if question.things.count > Self.mostShown { Text("And \(question.things.count - Self.mostShown) more") }
                }
                .textStyle(.bodySmall)
            }
            Text("You can restore \(question.things.count == 1 ? "it" : "them") from Recently deleted for \(BinnedItem.daysKept) days.").textStyle(.labelSmall).foregroundStyle(look.muted)
            HStack(spacing: Spacing.sm) {
                Button { decide(true) } label: {
                    Text("Delete")
                        .textStyle(.label)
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
            if tutor.key.ending == nil {
                Text("The tutor needs a Gemini API key").textStyle(.title)
                Text("Google makes one for you in AI Studio, and there's a free tier. You have to be 18 or over. What you write, and the cards you ask about, are sent to Google.")
                    .textStyle(.bodySmall)
                    .foregroundStyle(look.muted)
                Button(action: openSettings) { ChatCapsule(text: "Open settings", look: look) }.buttonStyle(.plain)
            } else {
                Text(tutor.conversation.chat.cardID == nil ? "Ask anything, or make cards from a topic, a YouTube link or your Craft notes." : "Ask about this card, or write a command.")
                    .textStyle(.bodySmall)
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

    private var suggestions: [String] {
        if tutor.conversation.chat.cardID == nil {
            return ["How is my studying going?"] + (tutor.craft.state == .connected ? ["Make cards from my Craft notes"] : [])
        }
        return hasSeenAnswer ? ["Explain the answer", "Show me an example"] : ["Give me a hint", "Explain what the question is asking"]
    }
}

/// Every chat, latest first.
private struct ChatList: View {
    let tutor: Tutor
    let look: ChatLook
    let open: (TutorChat) -> Void

    var body: some View {
        let chats = tutor.store.chats.all
        ScrollView {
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
            if chats.isEmpty { Text("No chats yet").textStyle(.body).foregroundStyle(look.muted) }
        }
    }

    private func row(_ chat: TutorChat) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.field)
        return VStack(alignment: .leading, spacing: 2) {
            Text(chat.title.isEmpty ? "Chat" : chat.title).textStyle(.labelLarge).lineLimit(1)
            HStack(spacing: 0) {
                Text(chat.lastOn, format: .relative(presentation: .named)).lineLimit(1)
                if chat.cost > 0 { Text(" · \(chat.cost.dollarText)") }
            }
            .textStyle(.labelSmall)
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
