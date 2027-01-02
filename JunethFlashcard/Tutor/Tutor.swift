import AppKit
import MCP
import Observation

/// The AI tutor: which chat is open, and what it needs to answer.
@Observable
final class Tutor {
    @ObservationIgnored let store: LibraryStore
    let key: TutorKey
    let spending: TutorSpending
    @ObservationIgnored let settings: UserDefaults
    @ObservationIgnored let gemini: Gemini
    @ObservationIgnored let claude: ClaudeCode
    @ObservationIgnored let now: () -> Date
    let craft: Craft
    let prerequisites: PrerequisiteFinder
    /// For small requests on the side.
    @ObservationIgnored let filler: FormFiller
    @ObservationIgnored let duplicates: DuplicateFinder
    /// Asks YouTube whether there's such a video.
    @ObservationIgnored let videoExists: (Video) async -> Bool

    /// Where messages are copied to. Tests have one of their own.
    @ObservationIgnored var board = NSPasteboard.general

    /// Closes the menu or the equation that's open in the panel, and says whether there was one. Escape does that first.
    @ObservationIgnored var closePopup: () -> Bool = { false }
    /// The chat in the panel.
    private(set) var conversation: Conversation
    /// Those that have been open since the app was, so that an answer can be finished in one that's been left.
    @ObservationIgnored private var open: [TutorChat.ID: Conversation] = [:]

    init(
        store: LibraryStore, key: TutorKey, settings: UserDefaults = .standard, gemini: Gemini = Gemini(), claude: ClaudeCode = .none, craft: Craft? = nil,
        duplicates: DuplicateFinder = .onDevice, videoExists: @escaping (Video) async -> Bool = { await YouTube.shared.details(of: $0) != nil },
        now: @escaping () -> Date = { .now }
    ) {
        (self.store, self.key, self.settings, self.gemini, self.now) = (store, key, settings, gemini, now)
        (self.claude, self.duplicates, self.videoExists) = (claude, duplicates, videoExists)
        self.craft = craft ?? Craft(keychain: Craft.standardKeychain, settings: settings)
        spending = TutorSpending(settings: settings)
        isClaudeOn = settings.object(forKey: Self.claudeKey) as? Bool ?? true
        ids = settings.dictionary(forKey: Self.idsKey) as? [String: String] ?? [:]
        claudes = settings.data(forKey: Self.claudesKey).flatMap { try? JSONDecoder().decode([String: ClaudeCode.Model].self, from: $0) } ?? [:]
        if claude.isInPlace(), settings.object(forKey: Self.claudeKey) == nil {
            // The first time there's a switch for it. Helium was the standard model then, and Claude takes over from it.
            settings.set(true, forKey: Self.claudeKey)
            if settings.string(forKey: TutorModel.storageKey) == TutorModel.standard.rawValue { settings.removeObject(forKey: TutorModel.storageKey) }
        }
        filler = FormFiller(store: store, key: key, spending: spending, gemini: gemini, claude: claude, now: now)
        prerequisites = PrerequisiteFinder(store: store, filler: filler)
        conversation = Conversation(TutorChat(title: "", model: "", startedOn: now()))
        conversation.tutor = self
        store.onRestore = { [weak self] in
            guard let self else { return }
            isClaudeOn = self.settings.object(forKey: Self.claudeKey) as? Bool ?? true
        }
        filler.usesClaude = { [weak self] in self?.hasClaude ?? false }
        store.chats.trim { !isToday($0) }
        // Google's terms allow what it found to be kept for two years.
        for chat in store.chats.all where now().timeIntervalSince(chat.lastOn) > 2 * 365 * 86_400 && chat.messages.contains(where: { !$0.sources.isEmpty }) {
            store.chats.delete(chat.id)
        }
    }

    // MARK: Models

    nonisolated static let claudeKey = "tutorClaude"

    /// Whether to use the learner's Claude plan.
    var isClaudeOn: Bool { didSet { settings.set(isClaudeOn, forKey: Self.claudeKey) } }
    /// Whether the learner can turn it on, which takes the script.
    var canHaveClaude: Bool { claude.isInPlace() }
    var hasClaude: Bool { isClaudeOn && canHaveClaude }

    var hasGemini: Bool { key.ending != nil }

    /// Those the learner can use: Gemini's with a key, and Claude's while it's on.
    var models: [TutorModel] { (hasGemini ? TutorModel.gemini : []) + (hasClaude ? TutorModel.claude : []) }

    /// The one that new chats have.
    var currentModel: TutorModel { TutorModel.current(in: settings, from: models) }

    /// The model itself, or the one for new chats if the learner has turned Claude off since. Only then, and with a key: Gemini costs
    /// something, so if Claude can't answer for any other reason, the chat says so and asks.
    func usable(_ model: TutorModel) -> TutorModel {
        model.isClaude && !isClaudeOn && hasGemini ? currentModel : model
    }

    // MARK: What the services say about their models

    private static let idsKey = "tutorModelIDs"
    private static let claudesKey = "tutorClaudeModels"

    /// What each model was last called by its service, with the version in it. Names like `opus` move on to newer ones.
    private var ids: [String: String]
    /// Which levels Claude's take, as Claude Code said. Empty with an older copy of the script, which can't pass one on.
    private var claudes: [String: ClaudeCode.Model]
    @ObservationIgnored private var hasAskedClaude = false

    /// A model's name with its version, which is what to show.
    func name(of model: TutorModel) -> String { model.name(as: ids[model.rawValue]) }

    /// The thinking levels that a model takes.
    func levels(of model: TutorModel) -> [ThinkingLevel] { model.levels ?? claudes[model.claudeName]?.levels ?? [] }

    /// Asks Claude Code about its models, once each time the app is open.
    func learnModels() async {
        guard hasClaude, !hasAskedClaude else { return }
        hasAskedClaude = true
        claudes = await claude.models()
        if let data = try? JSONEncoder().encode(claudes) { settings.set(data, forKey: Self.claudesKey) }
        for model in TutorModel.claude { if let id = claudes[model.claudeName]?.id { learn(id, of: model) } }
    }

    /// Each answer says which model gave it.
    func learn(_ id: String, of model: TutorModel) {
        guard TutorModel.version(in: id) != nil, ids[model.rawValue] != id else { return }
        ids[model.rawValue] = id
        settings.set(ids, forKey: Self.idsKey)
    }

    // MARK: Google Search

    private static let searchOffKey = "tutorSearchOffUntil"

    /// Off for a day after Gemini has refused it, as it does on the free tier.
    var canSearch: Bool { (settings.object(forKey: Self.searchOffKey) as? Date).map { now() >= $0 } ?? true }

    func stopSearching() { settings.set(now() + 86_400, forKey: Self.searchOffKey) }

    // MARK: Which chat

    /// What's attached when the chat is opened: the card in front of the learner, or nothing on the home screen.
    private static func standardContext(for card: Card.ID?) -> ChatContext { card.map(ChatContext.card) ?? .none }

    /// Brings up a card's chat, or the home screen's for `nil`. It carries on on the day it was started, and the next day
    /// there's a new one.
    func follow(_ card: Card.ID?) {
        let context = Self.standardContext(for: card)
        // Already there.
        guard conversation.chat.context != context || !isToday(conversation.chat) || conversation.chat.model.isEmpty else { return conversation.catchUp() }
        show(todaysChat(of: card) ?? fresh(context))
        conversation.catchUp()
    }

    /// Whether the open chat stays as the learner goes from card to card, and when it's closed and opened again. A card's own doesn't.
    var isStaying: Bool { conversation.chat.context.card == nil && !conversation.chat.model.isEmpty && isToday(conversation.chat) }

    /// For when another card comes up while the chat is open.
    func move(to card: Card.ID) {
        if isStaying { conversation.catchUp() } else { follow(card) }
    }

    /// The one that `follow` would carry on with.
    func todaysChat(of card: Card.ID?) -> TutorChat? { todaysChat(with: Self.standardContext(for: card)) }

    /// The last one with something attached.
    func todaysChat(with context: ChatContext) -> TutorChat? { store.chats.latest { $0.home == context && isToday($0) } }

    func startNew() { show(fresh(conversation.chat.context)) }

    /// Opens an earlier one, to be read again.
    func show(_ chat: TutorChat) {
        let next = open[chat.id] ?? Conversation(chat)
        next.tutor = self
        open[chat.id] = next
        // What was attached and never sent is gone once the chat is left.
        conversation.settle()
        next.settle()
        // One that nothing was written in isn't kept.
        if conversation.chat.messages.isEmpty { open[conversation.chat.id] = nil }
        conversation = next
    }

    func fresh(_ context: ChatContext) -> TutorChat {
        // One that's still empty will do.
        if conversation.chat.messages.isEmpty, conversation.chat.context == context, !conversation.chat.model.isEmpty { return conversation.chat }
        return TutorChat(context: context, title: "New chat", model: currentModel.rawValue, startedOn: now())
    }

    private func isToday(_ chat: TutorChat) -> Bool {
        let calendar = Calendar.current
        return calendar.studyDay(for: chat.lastOn) == calendar.studyDay(for: now())
    }

    /// Whether more can be written in a chat. An earlier one is only to be read.
    func canCarryOn(_ chat: TutorChat) -> Bool { isToday(chat) }

    /// An answer is copied as Markdown, as it was written. A message that's only a picture is copied as that.
    func copy(_ message: TutorChat.Message) {
        if message.text.isEmpty, let picture = message.pictures.first, let image = store.pictures.data(of: picture) { return board.write(image, named: picture.file) }
        board.clearContents()
        board.setString(message.text, forType: .string)
    }

    func delete(_ chat: TutorChat) {
        open[chat.id]?.stop()
        open[chat.id] = nil
        store.chats.delete(chat.id)
        if conversation.chat.id == chat.id { show(fresh(chat.context)) }
    }
}

/// A chat while it's open, and the answer that's being written in it.
@Observable
final class Conversation: Identifiable {
    enum State: Equatable {
        case idle
        /// Waiting for the first words.
        case thinking
        case writing
        /// It can be tried again.
        case failed(String)
    }

    private(set) var chat: TutorChat
    private(set) var state = State.idle
    /// The answer so far, and what was done in the app for it.
    private(set) var reply = ""
    private(set) var notes: [TutorChat.Note] = []
    private(set) var plan: [TutorChat.PlannedCards] = []
    @ObservationIgnored private var sources: [TutorChat.Source] = []
    @ObservationIgnored private var suggestions: String?
    /// What it has changed in the library for this answer.
    @ObservationIgnored private var changes: [LibraryChange] = []
    /// The cards it has made in this answer.
    @ObservationIgnored private var newCards: [Card.ID] = []
    /// How many topics it has added for the learner's last question, as `note_gap` does.
    @ObservationIgnored private var newTopics = 0
    /// The answers whose new cards are being compared with the others.
    private(set) var beingCompared: [TutorChat.Message.ID] = []
    var isLookingForDuplicates: Bool { !beingCompared.isEmpty }
    /// What the tutor is doing in the app right now.
    private(set) var activity: String?
    /// What the learner has to decide on before the tutor goes on.
    private(set) var question: Question?
    /// What else can be done about what went wrong.
    private(set) var offer: Offer?

    enum Offer {
        /// Claude couldn't answer, so Gemini could.
        case gemini
        /// Claude can answer, but without seeing the video.
        case geminiForVideo
    }

    struct Question: Identifiable, Equatable {
        let id = UUID()
        /// What would be deleted.
        let things: [String]
    }

    // What the learner hasn't sent yet.
    var draft = ""
    var draftQuote: String?
    var draftPictures: [Picture] = []
    /// The card that the learner means, when they threw one at a chat that has its deck.
    private(set) var pointed: Card.ID?
    /// The chat the learner came from, which is summed up with their next message.
    private(set) var carried: TutorChat.ID?
    /// The same once the message has been sent, until that's done.
    @ObservationIgnored private var bringing: TutorChat.ID?

    /// The learner's last message that answered a question of the tutor's right.
    private(set) var rightAnswer: TutorChat.Message.ID?

    @ObservationIgnored weak var tutor: Tutor?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var decision: CheckedContinuation<Bool, Never>?
    // For Claude, whose calls come one by one while it's still answering.
    /// Which answer it is, so that a call for one that was stopped does nothing.
    @ObservationIgnored private var answerNumber = 0
    @ObservationIgnored private var lastCall: Task<ToolReply, Never>?
    /// What it has done for this answer.
    @ObservationIgnored private var toolsUsed: [Value] = []
    /// What its message wants to delete, which is asked about all at once, and what the learner said.
    @ObservationIgnored private var deletions: [ToolCall] = []
    @ObservationIgnored private var mayDelete: Bool?
    @ObservationIgnored private var isAsking = false
    /// What its searches gave, where a real link can come from.
    @ObservationIgnored private var found = ""
    @ObservationIgnored private var hasWarnedOfVideo = false
    /// What Gemini is answering right now, and since when. Only a whole answer says what it cost.
    @ObservationIgnored private var asked: (model: TutorModel, size: Int, since: Date)?
    /// What the answer that's being written has taken so far, also when it had to be tried again.
    @ObservationIgnored private var usage: AnswerUsage?
    /// How much of this chat Gemini read last, which costs less to read again.
    @ObservationIgnored private var lastRead = 0
    /// How often the tutor can use its tools for one answer.
    private static let mostRounds = 30
    /// Gemini takes no more in one request.
    private static let mostVideos = 10

    var id: TutorChat.ID { chat.id }
    var isAnswering: Bool { state == .thinking || state == .writing }
    /// A message that was changed stops the answer that's being written, as it will be gone.
    var canSend: Bool { (!isAnswering || editing != nil) && !(isDraftBlank && draftPictures.isEmpty) }

    /// What a card asks when it's thrown at the chat. Until its answer has been seen, the tutor would only offer a hint.
    static func question(hasSeenAnswer: Bool) -> String { hasSeenAnswer ? "Explain this card" : "Give me a hint" }

    /// The last question that was put in the box, which is written out there.
    private(set) var typed: TypedQuestion?

    /// Puts a card's question in the box. What the learner has written there stays.
    func suggest(_ question: String) {
        let isUntouched = [true, false].contains { Self.question(hasSeenAnswer: $0) == draft }
        guard isDraftBlank || isUntouched, editing == nil else { return }
        (draft, typed) = (question, TypedQuestion(text: question))
    }

    func point(at card: Card.ID) { pointed = card }

    /// Only while nothing has been sent, or if there's more in it than before: the tutor can't be made to forget anything.
    func attach(_ context: ChatContext) {
        chat.context = context
        if let pointed, tutor?.has(pointed, context) != true { self.pointed = nil }
        // Then only what the learner writes counts.
        if context == .none { carried = nil }
        // One that nothing was written in isn't kept.
        if !chat.messages.isEmpty { save() }
    }

    /// Goes back to what was attached when something was last sent.
    func settle() {
        if chat.context != chat.home { attach(chat.home) }
    }

    func leaveCarried() { carried = nil }

    /// Takes over what was typed in the chat that the learner comes from and not sent, and the chat itself to be summed up.
    func takeOver(from other: Conversation) {
        other.cancelEditing()
        cancelEditing()
        // Something may have been left here too.
        if !other.isDraftBlank { draft = isDraftBlank ? other.draft : "\(draft)\n\(other.draft)" }
        draftQuote = other.draftQuote ?? draftQuote
        draftPictures += other.draftPictures.filter { picture in !draftPictures.contains { $0.file == picture.file } }
        pointed = (other.pointed ?? pointed).flatMap { tutor?.has($0, chat.context) == true ? $0 : nil }
        // With no context, only what the learner writes counts.
        let source = other.chat.messages.isEmpty ? other.carried : other.id
        if chat.context != .none, let source, tutor?.canBring(source, to: chat) == true { carried = source }
        (other.draft, other.draftQuote, other.draftPictures, other.pointed, other.carried) = ("", nil, [], nil, nil)
    }

    /// Also for a code block that nothing has been written in.
    private var isDraftBlank: Bool { draft.allSatisfy { $0.isWhitespace || "`~$".contains($0) } }

    init(_ chat: TutorChat) { self.chat = chat }

    /// The one that answers next. What's saved is changed only once it does, so that Claude has its chats back when it's on again.
    var model: TutorModel {
        let model = TutorModel.named(chat.model) ?? .standard
        return tutor?.usable(model) ?? model
    }

    /// Whether the learner has switched this chat to another model than new ones have.
    private(set) var isModelPicked = false

    /// Switches only this chat to another model, which reads what the others said before.
    func use(_ model: TutorModel) {
        (chat.model, isModelPicked) = (model.rawValue, true)
        // One that nothing was written in isn't kept.
        if !chat.messages.isEmpty { save() }
    }

    /// The levels to choose from, which are none if the model takes none.
    var levels: [ThinkingLevel] { tutor?.levels(of: model) ?? [] }

    /// How much the model thinks: what was chosen, or the nearest it takes, as each model has its own.
    var level: ThinkingLevel? { (chat.level ?? model.standardLevel).nearest(in: levels) }

    /// Only for this chat, from the next answer on.
    func think(_ level: ThinkingLevel) {
        chat.level = level
        // One that nothing was written in isn't kept.
        if !chat.messages.isEmpty { save() }
    }

    /// Takes the model from the settings, until something is written or another is picked.
    func catchUp() {
        guard let tutor, chat.messages.isEmpty else { return }
        if isModelPicked, TutorModel.named(chat.model).map(tutor.models.contains) == true { return }
        isModelPicked = false
        let model = tutor.currentModel.rawValue
        if chat.model != model { chat.model = model }
    }

    // MARK: Asking

    /// Sends what's been written. If it's a changed message and the tutor has done something in the app since, the learner is asked first.
    /// What it only noted about them came from the message that's gone, so that's undone without asking.
    /// - Parameters:
    ///   - undoing: What they said to that.
    ///   - hasSeenAnswer: Whether the learner has seen a card's answer. `nil` while they aren't studying.
    func send(undoing: Bool? = nil, hasSeenAnswer: ((Card.ID) -> Bool)?) {
        guard canSend else { return }
        var undoing = undoing
        if undoing == nil, let editing, let tutor {
            let done = doneSince(editing).filter { tutor.store.standing(of: $0) == .asLeft }
            if !done.allSatisfy(\.isOnTheSide) { return undoQuestion = UndoQuestion(done: done.summary) }
            undoing = true
        }
        undoQuestion = nil
        let changed = editing, next = setAside
        let message = TutorChat.Message(
            sender: .you, text: draft.trimmingCharacters(in: .whitespacesAndNewlines), date: tutor?.now() ?? .now,
            quote: draftQuote, pictures: draftPictures
        )
        (draft, draftQuote, draftPictures) = ("", nil, [])
        let (left, notes) = changed.map { goBack(to: $0, undoing: undoing ?? false) } ?? ([], [])
        ask(message, left: left, notes: notes, hasSeenAnswer: hasSeenAnswer)
        // What they were writing before is for after that.
        if let next { (draft, draftQuote, draftPictures) = next }
    }

    // MARK: Changing a message

    /// The message that's back in the box, to be changed.
    private(set) var editing: TutorChat.Message.ID?
    /// What was in the box before it.
    @ObservationIgnored private var setAside: (draft: String, quote: String?, pictures: [Picture])?

    /// What the tutor did after a message, for the learner to say whether to undo it.
    struct UndoQuestion: Equatable {
        let done: [TutorChat.Note]
    }

    private(set) var undoQuestion: UndoQuestion?

    /// Goes back to changing the message.
    func cancelUndoQuestion() { undoQuestion = nil }

    /// What was done in the app for a message and everything after it.
    private func doneSince(_ id: TutorChat.Message.ID) -> [LibraryChange] {
        guard let index = chat.messages.firstIndex(where: { $0.id == id }) else { return [] }
        return LibraryChange.combined(chat.messages[index...].flatMap { $0.left + $0.changes } + changes)
    }

    /// Whether the chat can go back to just before a message. What only the models needed is gone after the day of the chat.
    func canEdit(_ message: TutorChat.Message) -> Bool {
        message.sender == .you && tutor?.canCarryOn(chat) == true && message.start.map { $0.steps < chat.steps.count } == true
    }

    /// Puts a message in the box again. Nothing in the chat changes until it's sent.
    func edit(_ id: TutorChat.Message.ID) {
        guard let message = chat.messages.first(where: { $0.id == id }), canEdit(message) else { return }
        if editing == nil { setAside = (draft, draftQuote, draftPictures) }
        (editing, typed, undoQuestion) = (id, nil, nil)
        (draft, draftQuote, draftPictures) = (message.text, message.quote, message.pictures)
    }

    /// Leaves the message as it was, and brings back what was in the box.
    func cancelEditing() {
        guard editing != nil else { return }
        (draft, draftQuote, draftPictures) = setAside ?? ("", nil, [])
        (editing, setAside, undoQuestion) = (nil, nil, nil)
    }

    /// Takes the chat back to just before a message, which is gone along with everything after it.
    /// - Parameter undoing: Whether what was done in the app since is undone too.
    /// - Returns: What of that is still there, and what to tell the learner.
    private func goBack(to id: TutorChat.Message.ID, undoing: Bool) -> (left: [LibraryChange], notes: [TutorChat.Note]) {
        (editing, setAside) = (nil, nil)
        // What was done for an answer that isn't finished counts too.
        if isAnswering { stop() } else if !notes.isEmpty || !changes.isEmpty { finish() }
        guard let tutor, let index = chat.messages.firstIndex(where: { $0.id == id }), let start = chat.messages[index].start else { return ([], []) }
        let done = stillThere(doneSince(id), tutor)
        let left = undoing ? tutor.store.undo(done) : done
        forget(from: index)
        chat.steps = Array(chat.steps.prefix(start.steps))
        (chat.told, chat.attached, chat.brought, chat.isPlanSeen) = (start.told, start.attached, start.brought, start.isPlanSeen)
        // What went along with it does so again.
        if let other = start.carried, chat.context != .none, tutor.canBring(other, to: chat) { carried = other }
        if let card = start.pointed, tutor.has(card, chat.context) { pointed = card }
        (state, offer, bringing) = (.idle, nil, nil)
        return (left, undoing ? Self.notes(undone: done.filter { !left.contains($0) }, left: left) : [])
    }

    private static func notes(undone: [LibraryChange], left: [LibraryChange]) -> [TutorChat.Note] {
        func text(_ changes: [LibraryChange]) -> String { changes.summary.map { $0.text.prefix(1).lowercased() + $0.text.dropFirst() }.joined(separator: ", ") }
        var notes: [TutorChat.Note] = []
        let undone = undone.filter { !$0.isOnTheSide }, left = left.filter { !$0.isOnTheSide }
        if !undone.isEmpty { notes.append(.init(symbol: "arrow.uturn.backward", text: "Undone: \(text(undone))")) }
        if !left.isEmpty { notes.append(.init(symbol: "pin", text: "Kept, as you've changed it since: \(text(left))")) }
        return notes
    }

    /// - Parameters:
    ///   - left: What was done for the message before it was changed, and is still there.
    ///   - notes: What was undone.
    private func ask(_ message: TutorChat.Message, left: [LibraryChange], notes: [TutorChat.Note], hasSeenAnswer: ((Card.ID) -> Bool)?) {
        guard let tutor else { return }
        // What was done before something went wrong still has to be there to see.
        if !self.notes.isEmpty || !changes.isEmpty { finish() }
        var message = message
        message.start = .init(
            steps: chat.steps.count, told: chat.told, attached: chat.attached, brought: chat.brought, isPlanSeen: chat.isPlanSeen,
            carried: carried ?? bringing, pointed: pointed
        )
        (message.left, message.notes) = (left, notes)
        var content = tell(tutor, hasSeenAnswer: hasSeenAnswer)
        if !left.isEmpty { content.append(Gemini.text(TutorRules.done(left, isEdited: true))) }
        content += message.pictures.map(Self.image)
        content += LinkCheck.videos(in: message.text).prefix(Self.mostVideos).map(Self.video)
        let quote = message.quote.map { "About this part of your answer:\n> \($0.replacingOccurrences(of: "\n", with: "\n> "))\n\n" } ?? ""
        content.append(Gemini.text(quote + (message.text.isEmpty ? "(Only a picture.)" : message.text)))

        (hasWarnedOfVideo, newTopics, usage) = (false, 0, nil)
        // Kept for when the card is gone.
        switch chat.context {
        case .card(let id): chat.title = tutor.store.card(id)?.plainTitle ?? chat.title
        case .deck(let id): chat.title = tutor.store.deck(id)?.title ?? chat.title
        case .allDecks: chat.title = "All decks"
        case .none: if chat.messages.isEmpty { name(after: message.text, tutor) }
        }
        // One that couldn't be summed up with the last message is still to come.
        (bringing, carried) = (carried ?? bringing, nil)
        // They've read the plan, whatever they say to it.
        if chat.messages.last?.plan.isEmpty == false { chat.isPlanSeen = true }
        chat.messages.append(message)
        chat.steps.append(Gemini.input(content))
        save()
        run()
    }

    /// What the app says along with the learner's next message: what's attached, and what has changed since the last one. It always goes
    /// at the end, as what was sent before has to stay as it is: the models charge much less for what they've read already.
    private func tell(_ tutor: Tutor, hasSeenAnswer: ((Card.ID) -> Bool)?) -> [Value] {
        let store = tutor.store, date = tutor.now(), attachment = tutor.attachment(chat.context, hasSeenAnswer: hasSeenAnswer)
        let isNew = chat.steps.isEmpty || chat.attached?.context != chat.context
        var texts: [String] = [], shown: [Card] = []
        if chat.steps.isEmpty {
            texts.append(TutorRules.opening(attachment, on: date))
        } else if isNew {
            texts.append(TutorRules.change(to: attachment, on: date))
        }
        if isNew, let card = chat.cardID.flatMap(store.card) { shown.append(card) }
        if let id = pointed, let card = store.card(id), let deck = store.deck(containing: id) {
            texts.append(TutorRules.pointing(at: card, deck, prerequisites: MemoryTools.prerequisites(of: card, in: store), hasSeenAnswer: hasSeenAnswer?(id) ?? false, on: date))
            shown.append(card)
        }
        pointed = nil

        // The card that it was told about before, which may be part of more by now.
        let known = (chat.told?.card).flatMap(store.card)
        if let known, shown.isEmpty, let news = TutorRules.news(known, since: chat.told, hasSeenAnswer: hasSeenAnswer?(known.id) ?? false) { texts.append(news) }
        if !isNew, let told = chat.attached, let news = TutorRules.news(attachment, since: told, known: known?.id ?? shown.last?.id) { texts.append(news) }

        if let card = shown.last ?? known {
            let before = chat.told?.card == card.id ? chat.told : nil
            // Once seen, always seen.
            chat.told = .init(
                card: card.id, hasSeenAnswer: (hasSeenAnswer?(card.id) ?? false) || (before?.hasSeenAnswer ?? false), revision: card.revision, name: card.name,
                hasPrerequisites: before?.hasPrerequisites
            )
        } else {
            chat.told = nil
        }
        let before = isNew ? nil : chat.attached?.seen, seen = attachment.seen?.map(\.id)
        chat.attached = .init(context: chat.context, list: Self.listed(attachment), seen: seen.map { Array(Set($0).union(before ?? [])) } ?? before)
        return texts.map(Gemini.text) + shown.flatMap { $0.front + $0.back }.compactMap(\.picture).map(Self.image)
    }

    private static func listed(_ attachment: Attachment) -> [String: String] {
        Dictionary(attachment.list.map { ($0.id.uuidString, $0.text) }) { $1 }
    }

    /// Calls the chat after the learner's first message: what that starts with, until it's been summed up. A short one is a title by itself.
    private func name(after text: String, _ tutor: Tutor) {
        chat.title = Self.title(text)
        guard text.count > ChatSummary.longestPlain, tutor.filler.canWork else { return }
        Task { [weak self] in
            var cost = 0.0
            let title = try? await ChatSummary.title(for: text, with: tutor.filler) { cost += $0 }
            guard let self else { return }
            chat.cost += cost
            // The learner may have changed it since.
            if let title, chat.messages.first?.text == text { chat.title = title }
            save()
        }
    }

    /// Asks again after something went wrong.
    func tryAgain() {
        guard case .failed = state else { return }
        run()
    }

    /// Has Gemini answer in this chat after Claude couldn't. New chats keep their model.
    func askGemini() {
        guard case .failed = state else { return }
        chat.model = TutorModel.standard.rawValue
        run()
    }

    /// Keeps what was written so far.
    func stop() {
        task?.cancel()
        task = nil
        countUnfinished()
        decide(false)
        // It may have been about to do more.
        undoQuestion = nil
        // Claude may still ask for a tool, which isn't for the next answer.
        answerNumber += 1
        guard isAnswering else { return }
        // Claude only says what it has written at the end, so it's guessed: a token is about four letters.
        if let taken = usage, taken.isOnPlan, taken.isEstimated { usage?.output = max(taken.output, reply.count / 4) }
        if !reply.isEmpty || !notes.isEmpty {
            // The models only take back their own steps whole, so they're told in words.
            let done = notes.isEmpty ? "" : "\nBefore that, you did this: \(notes.map(\.text).joined(separator: ", "))."
            chat.steps.append(Gemini.input([Gemini.text("<app>\nThe learner stopped your answer here:\n\(reply)\(done)\n</app>")]))
        }
        finish()
    }

    /// The learner's answer to what would be deleted.
    func decide(_ isYes: Bool) {
        question = nil
        decision?.resume(returning: isYes)
        decision = nil
    }

    private static func title(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Picture"
        return line.count > 60 ? line.prefix(59).trimmingCharacters(in: .whitespaces) + "…" : line
    }

    // MARK: Answering

    private func run() {
        (state, reply, offer) = (.thinking, "", nil)
        task = Task { [weak self] in
            do {
                try await self?.answer()
            } catch is CancellationError {
                // `stop` has already put things in order.
            } catch {
                self?.fail(error)
            }
        }
    }

    /// Asks the model, and does what it asks for in the app, until it has nothing more to ask for.
    private func answer() async throws {
        guard let tutor else { return }
        if let saved = TutorModel.named(chat.model), model != saved { chat.model = model.rawValue }
        if model.isClaude { return try await answer(with: model, tutor) }
        guard let key = try await tutor.key.readForUse() else {
            throw Gemini.Failure.other("Add your Gemini API key in the settings first.")
        }
        try await tellPrerequisites(tutor)
        try await tellSummary(tutor)
        noteAsked()
        for _ in 0..<Self.mostRounds {
            let turn = try await round(tutor, key)
            let calls = turn.steps.compactMap(\.objectValue).filter { $0["type"] == "function_call" }
            guard !calls.isEmpty else {
                chat.steps += turn.steps
                if turn.isCutShort { reply += "\n\n*The answer was too long, and stops here.*" }
                guard !reply.isEmpty || !notes.isEmpty || !plan.isEmpty else { throw Gemini.Failure.other("Gemini didn't say anything. Try again.") }
                return try await close(tutor, isGrounded: !sources.isEmpty)
            }
            let results = await use(tutor, calls)
            // `stop` has told Gemini about them in words.
            try Task.checkCancellation()
            // Together, as Gemini refuses a call that has no result.
            chat.steps += turn.steps + results
            save()
        }
        throw Gemini.Failure.other("The tutor couldn't finish this. Try asking for less at once.")
    }

    /// Takes out links that may be made up, and puts the answer among the messages.
    private func close(_ tutor: Tutor, isGrounded: Bool) async throws {
        reply = await LinkCheck.clean(reply, isGrounded: isGrounded, known: known(tutor.store) + "\n" + found, videoExists: tutor.videoExists)
        try Task.checkCancellation()
        finish()
    }

    // MARK: Another answer

    private var lastQuestion: Int? { chat.messages.lastIndex { $0.sender == .you } }

    /// Keeps how things are now that everything has been said for the last message, for another answer to start from.
    private func noteAsked() {
        // After something went wrong, there can be more than the message.
        guard let index = lastQuestion, let start = chat.messages[index].start, chat.steps.count == start.steps + 1 else { return }
        let asked = TutorChat.Asked(told: chat.told, attached: chat.attached, isPlanSeen: chat.isPlanSeen)
        chat.messages[index].start?.asked = asked
    }

    /// Whether the last answer can be written again. What only the models needed is gone after the day of the chat.
    var canRegenerate: Bool {
        guard state == .idle, tutor?.canCarryOn(chat) == true, chat.messages.last?.sender == .tutor, let index = lastQuestion, let start = chat.messages[index].start else { return false }
        return start.asked != nil && chat.steps.count > start.steps
    }

    /// Writes the last answer again. What was done in the app for it stays, and the tutor is told, so that it isn't done twice.
    /// - Parameter hasSeenAnswer: As in `send`.
    func regenerate(hasSeenAnswer: ((Card.ID) -> Bool)?) {
        guard canRegenerate, let tutor, let index = lastQuestion, let start = chat.messages[index].start, let asked = start.asked else { return }
        let left = stillThere(chat.messages[index...].flatMap(\.changes), tutor)
        forget(from: index + 1)
        chat.steps = Array(chat.steps.prefix(start.steps + 1))
        (chat.told, chat.attached, chat.isPlanSeen) = (asked.told, asked.attached, asked.isPlanSeen)
        if !left.isEmpty {
            putInMessage(TutorRules.done(left, isEdited: false))
            chat.messages[index].left = LibraryChange.combined(chat.messages[index].left + left)
        }
        // What has changed since, such as the card itself. What they've thrown at the chat is for their next message.
        let next = pointed
        pointed = nil
        putInMessage(tell(tutor, hasSeenAnswer: hasSeenAnswer))
        pointed = next
        usage = nil
        save()
        run()
    }

    private func stillThere(_ changes: [LibraryChange], _ tutor: Tutor) -> [LibraryChange] {
        LibraryChange.combined(changes).filter { tutor.store.standing(of: $0) != .gone }
    }

    /// Takes away the messages from a place on.
    private func forget(from index: Int) {
        chat.messages.removeSubrange(index...)
        let ids = Set(chat.messages.map(\.id))
        // The cards are still there to choose from.
        for index in (chat.duplicates ?? []).indices where chat.duplicates?[index].message.map(ids.contains) == false { chat.duplicates?[index].message = nil }
        rightAnswer = nil
    }

    // MARK: Claude

    /// Asks Claude, which does all its rounds by itself and asks the app for its tools in the meantime.
    private func answer(with model: TutorModel, _ tutor: Tutor) async throws {
        guard tutor.canHaveClaude else { throw ClaudeCode.Failure.notSetUp }
        guard tutor.isClaudeOn else { throw ClaudeCode.Failure.turnedOff }
        if !hasWarnedOfVideo, chat.steps.last.map(Self.hasVideo) == true {
            hasWarnedOfVideo = true
            throw ClaudeCode.Failure.video
        }
        try await tellPrerequisites(tutor)
        try await tellSummary(tutor)
        noteAsked()
        answerNumber += 1
        let number = answerNumber
        (toolsUsed, deletions, mayDelete, isAsking, found, lastCall) = ([], [], nil, false, "", nil)
        let request = ClaudeCode.Request(
            model: model.claudeName,
            instructions: TutorRules.instructions(TutorPrompt.current(in: tutor.settings), isClaude: true),
            content: ClaudeSteps.content(chat.steps) { tutor.store.pictures.toSend($0, takesHEIC: false) },
            tools: TutorTools.all + tutor.craft.tools,
            effort: level
        )
        let answer = tutor.claude.answer(request) { [weak self] call in
            await self?.use(call, for: number) ?? ToolReply(text: "The chat was closed.", isError: true)
        }
        let before = usage
        for try await event in answer {
            try Task.checkCancellation()
            switch event {
            case .text(let text):
                (state, activity) = (.writing, nil)
                reply += text
            case .model(let id): tutor.learn(id, of: model)
            case .used(let count):
                let new = AnswerUsage(model: model.rawValue, input: count.input, output: count.output, cost: count.cost, isOnPlan: true, isEstimated: count.cost == nil)
                usage = before.map { $0 + new } ?? new
            case .started: (deletions, mayDelete, isAsking) = ([], nil, true)
            case .wants(let call): if TutorTools.isDeletion(call) { deletions.append(call) }
            case .asked: isAsking = false
            case .searching: (state, activity) = (.thinking, "Searching the web")
            case .found(let text): found += text + "\n"
            case .finished(let isCutShort):
                guard !reply.isEmpty || !notes.isEmpty || !plan.isEmpty else { throw ClaudeCode.Failure.other("Claude didn't say anything. Try again.") }
                chat.steps.append(ClaudeSteps.step(reply, tools: toolsUsed))
                toolsUsed = []
                if isCutShort { reply += "\n\n*The answer was too long, and stops here.*" }
                return try await close(tutor, isGrounded: false)
            }
        }
        try Task.checkCancellation()
        throw ClaudeCode.Failure.cutOff
    }

    /// Runs one of the app's tools for Claude, one after the other.
    private func use(_ call: ToolCall, for number: Int) async -> ToolReply {
        let before = lastCall
        let task = Task { [weak self] in
            _ = await before?.value
            return await self?.run(call, for: number) ?? ToolReply(text: "The chat was closed.", isError: true)
        }
        lastCall = task
        return await task.value
    }

    private func run(_ call: ToolCall, for number: Int) async -> ToolReply {
        let stopped = ToolReply(text: "The learner stopped the answer, so this wasn't done.", isError: true)
        var isOver: Bool { number != answerNumber || !isAnswering }
        guard let tutor, !isOver else { return stopped }
        if TutorTools.isDeletion(call), mayDelete == nil {
            // The rest of what it wants to delete is still being read.
            for _ in 0..<100 where isAsking && !isOver { try? await Task.sleep(for: .milliseconds(20)) }
            guard !isOver else { return stopped }
            let tools = TutorTools(store: tutor.store, craft: tutor.craft)
            let things = (deletions.isEmpty ? [call] : deletions).compactMap(tools.target)
            if state == .writing { state = .thinking }
            mayDelete = things.isEmpty ? true : await ask(things)
            guard !isOver else { return stopped }
        }
        let result = await use(tutor, [["name": .string(call.tool), "arguments": .object(call.arguments)]], mayDelete: mayDelete).first?.objectValue
        let text = result?["result"]?.arrayValue?.first?.objectValue?["text"]?.stringValue ?? ""
        let reply = ToolReply(text: text, isError: result?["is_error"]?.boolValue ?? false)
        if !isOver { toolsUsed.append(ClaudeSteps.tool(call, reply)) }
        return reply
    }

    /// Counts what something on the side has cost.
    private func prepare(_ cost: Double) {
        chat.cost += cost
        let new = AnswerUsage(model: model.rawValue, isOnPlan: usage?.isOnPlan ?? model.isClaude, preparation: cost)
        usage = usage.map { $0 + new } ?? new
    }

    // MARK: Prerequisites

    /// Works out what the learner should know before the card, unless that's been done, and says so in the message that's
    /// about to be sent. If it can't be done, the tutor is asked to do it instead.
    private func tellPrerequisites(_ tutor: Tutor) async throws {
        guard let id = chat.cardID, let told = chat.told, told.card == id, told.hasPrerequisites != true, chat.steps.last?.objectValue?["type"] == "user_input" else { return }
        if tutor.prerequisites.isNeeded(id) {
            activity = "Working out what to know first"
            defer { activity = nil }
            try? await tutor.prerequisites.find(id) { [weak self] in self?.prepare($0) }
            try Task.checkCancellation()
        }
        guard let card = tutor.store.card(id), let deck = tutor.store.deck(containing: id) else { return }
        let known = MemoryTools.prerequisites(of: card, in: tutor.store)
        if chat.steps.count == 1, var step = chat.steps[0].objectValue, var content = step["content"]?.arrayValue, !content.isEmpty {
            content[0] = Gemini.text(TutorRules.opening(.card(card, deck, prerequisites: known, hasSeenAnswer: told.hasSeenAnswer), on: tutor.now()))
            step["content"] = .array(content)
            chat.steps[0] = .object(step)
            chat.told?.revision = card.revision
            chat.told?.name = card.name
        } else if known != nil || told.hasPrerequisites == nil {
            // Once is enough to ask for them.
            putInMessage(TutorRules.update(prerequisites: known))
        }
        chat.told?.hasPrerequisites = known != nil
        save()
    }

    // MARK: From another chat

    /// Sums up the chat that the learner comes from, and says it in the message that's about to be sent. It stays there, so it's only said
    /// once. If it can't be done, the chat goes along with the next message instead.
    private func tellSummary(_ tutor: Tutor) async throws {
        guard let id = bringing else { return }
        guard let other = tutor.store.chats[id], chat.steps.last?.objectValue?["type"] == "user_input" else { return bringing = nil }
        activity = "Summing up the last chat"
        defer { activity = nil }
        do {
            let isHidden = other.told.map { !$0.hasSeenAnswer } ?? false
            let text = try await ChatSummary.sum(up: other, isHidden: isHidden, with: tutor.filler) { prepare($0) }
            try Task.checkCancellation()
            putInMessage(TutorRules.summary(text, of: tutor.title(of: other)))
            chat.brought = (chat.brought ?? []).filter { $0.chat != id } + [.init(chat: id, messages: other.messages.count, last: other.messages.last?.id, text: text)]
            bringing = nil
            save()
        } catch {
            (carried, bringing) = (id, nil)
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
        }
    }

    /// Adds something to the message that's about to be sent, after the rest of what the app says in it.
    private func putInMessage(_ text: String) { putInMessage([Gemini.text(text)]) }

    private func putInMessage(_ parts: [Value]) {
        guard let last = chat.steps.indices.last, var step = chat.steps[last].objectValue, var content = step["content"]?.arrayValue else { return }
        content.insert(contentsOf: parts, at: content.prefix { $0.objectValue?["text"]?.stringValue?.hasPrefix("<app>") == true }.count)
        step["content"] = .array(content)
        chat.steps[last] = .object(step)
    }

    // MARK: Gemini

    /// One request and what comes back.
    private func round(_ tutor: Tutor, _ key: String) async throws -> Gemini.Turn {
        let date = tutor.now()
        if let limit = tutor.spending.reachedLimit(on: date) {
            throw Gemini.Failure.other("You've reached your limit of $\(Int(limit)) for \(date.formatted(.dateTime.month(.wide))). You can change it in the settings.")
        }
        let model = model
        let request = Gemini.Request(
            model: model.rawValue,
            instructions: TutorRules.instructions(TutorPrompt.current(in: tutor.settings)),
            steps: Self.withImages(ClaudeSteps.forGemini(chat.steps), from: tutor.store.pictures),
            tools: TutorTools.all + tutor.craft.tools,
            thinking: level?.rawValue
        )
        do {
            return try await run(request, tutor, key, model, date)
        } catch let failure as Gemini.Failure where failure.isRefusal && hasVideo {
            // Left in, every later message would be refused too.
            chat.steps = chat.steps.map(Self.withoutVideos)
            save()
            throw Gemini.Failure.other("Gemini can't open this video. Only public ones work, so paste its transcript instead.")
        }
    }

    /// With Google Search if Gemini allows it, which it doesn't on the free tier.
    private func run(_ request: Gemini.Request, _ tutor: Tutor, _ key: String, _ model: TutorModel, _ date: Date) async throws -> Gemini.Turn {
        guard tutor.canSearch else { return try await receive(request, tutor, key, model, date) }
        let before = reply
        do {
            var request = request
            request.tools.append(TutorTools.search)
            return try await receive(request, tutor, key, model, date)
        } catch let failure as Gemini.Failure where failure.isRefusal && reply == before {
            let turn = try await receive(request, tutor, key, model, date)
            tutor.stopSearching()
            return turn
        }
    }

    private func receive(_ request: Gemini.Request, _ tutor: Tutor, _ key: String, _ model: TutorModel, _ date: Date) async throws -> Gemini.Turn {
        // What it says after using a tool is a paragraph of its own.
        var isApart = reply.isEmpty, result: Gemini.Turn?
        asked = (model, request.size, date)
        for try await event in tutor.gemini.answer(request, key: key) {
            try Task.checkCancellation()
            switch event {
            case .text(let text):
                (state, activity) = (.writing, nil)
                reply += (isApart ? "" : "\n\n") + text
                isApart = true
            case .finished(let turn):
                let cost = model.cost(of: turn.usage, on: date)
                chat.cost += cost
                tutor.spending.add(cost, on: date)
                count(turn.usage, of: model, cost)
                (asked, lastRead) = (nil, turn.usage.input)
                if let id = turn.model { tutor.learn(id, of: model) }
                result = turn
            }
        }
        try Task.checkCancellation()
        guard let result else { throw Gemini.Failure.cutOff }
        takeSources(from: result)
        return result
    }

    /// Adds about what an answer has cost that was stopped or cut off. Google doesn't say whether it charges for one, so it may be
    /// too much, but the learner's limit still holds.
    private func countUnfinished() {
        guard let asked, let tutor else { return }
        self.asked = nil
        let date = tutor.now()
        let taken = Gemini.Usage(input: asked.size, cached: min(lastRead, asked.size), output: asked.model.written(in: date.timeIntervalSince(asked.since)))
        let cost = asked.model.cost(of: taken, on: date)
        chat.cost += cost
        tutor.spending.add(cost, on: date)
        count(taken, of: asked.model, cost, isEstimated: true)
    }

    private func count(_ taken: Gemini.Usage, of model: TutorModel, _ cost: Double, isEstimated: Bool = false) {
        let new = AnswerUsage(model: model.rawValue, input: taken.input + taken.toolUse, output: taken.output + taken.thought, cost: cost, isEstimated: isEstimated)
        usage = usage.map { $0 + new } ?? new
    }

    // MARK: Using the app

    /// - Parameter answer: What the learner has already said about deleting.
    private func use(_ tutor: Tutor, _ calls: [[String: Value]], mayDelete answer: Bool? = nil) async -> [Value] {
        let tools = TutorTools(store: tutor.store, craft: tutor.craft)
        let wanted = calls.map { ToolCall(tool: $0["name"]?.stringValue ?? "", arguments: $0["arguments"]?.objectValue ?? [:]) }
        // Asked about all at once. One that isn't there is left to the tool to refuse.
        let things = wanted.filter(TutorTools.isDeletion).compactMap(tools.target)
        let mayDelete = if let answer { answer } else { things.isEmpty ? true : await ask(things) }
        var results: [Value] = []
        for (call, step) in zip(wanted, calls) {
            if Task.isCancelled { break }
            let before = tutor.store.library, topics = before.topics.count, isAdding = MemoryTools(store: tutor.store).isAdding(call)
            activity = TutorTools.activity(call.tool)
            let result = if TutorTools.isDeletion(call) && !mayDelete {
                TutorTools.Result(text: "The learner said no, so nothing was deleted.", isError: true)
            } else if let answer = planning(call) ?? untested(call) {
                answer
            } else if isAdding, newTopics >= MemoryTools.mostNewTopics {
                TutorTools.Result(text: "You've added \(MemoryTools.mostNewTopics) topics for this question, which is the most. Leave this one.", isError: true)
            } else {
                await tools.run(call)
            }
            // Those that only read something take time, in which the learner can change things.
            if !tutor.craft.has(call.tool) { changes += LibraryChange.between(before, tutor.store.library) }
            if isAdding, tutor.store.library.topics.count > topics { newTopics += 1 }
            if call.tool == "set_prerequisites", !result.isError { chat.told?.hasPrerequisites = true }
            if call.tool == "add_cards", !result.isError { newCards += Self.cards(in: result.text) }
            if call.tool == "record_topic_result", !result.isError, call.arguments["result"]?.stringValue == Topic.Grade.right.rawValue,
               let answer = chat.messages.last(where: { $0.sender == .you }) {
                rightAnswer = answer.id
            }
            if let note = result.note { notes.append(note) }
            results.append([
                "type": "function_result", "name": .string(call.tool), "call_id": step["id"] ?? "", "is_error": .bool(result.isError),
                "result": [Gemini.text(result.text)]
            ])
        }
        // It knows what it has just written on the card.
        if let card = (chat.told?.card).flatMap(tutor.store.card) { chat.told?.revision = card.revision }
        if let attached = chat.attached { chat.attached?.list = Self.listed(tutor.attachment(attached.context, hasSeenAnswer: nil)) }
        if state == .writing { state = .thinking }
        return results
    }

    /// Looks after plans, and keeps many cards from being made without one. `nil` for anything else.
    private func planning(_ call: ToolCall) -> TutorTools.Result? {
        if call.tool == "propose_cards" {
            plan = (call.arguments["topics"]?.arrayValue ?? []).compactMap { item in
                guard let topic = item.objectValue?["topic"]?.stringValue, let count = item.objectValue?["cards"]?.intValue, count > 0 else { return nil }
                return .init(topic: topic, count: count)
            }
            return plan.isEmpty ? .init(text: "Give each topic a name and how many cards it would have.", isError: true) : .init(text: "The learner sees it now. Stop here, and wait for their answer.")
        }
        guard call.tool == "add_cards", chat.isPlanSeen != true,
              newCards.count + (call.arguments["cards"]?.arrayValue?.count ?? 0) > TutorTools.mostWithoutPlan else { return nil }
        return .init(text: "That's more than \(TutorTools.mostWithoutPlan) cards, so none were added. Call propose_cards first, and wait for the learner to agree.", isError: true)
    }

    /// Before the tutor has said anything, no question of its own can have been answered, so nothing shows what the learner knows.
    private func untested(_ call: ToolCall) -> TutorTools.Result? {
        guard call.tool == "record_topic_result", call.arguments["result"]?.stringValue != Topic.Grade.wrong.rawValue,
              !chat.messages.contains(where: { $0.sender == .tutor && !$0.text.isEmpty }) else { return nil }
        return .init(text: "Nothing was recorded, as you haven't asked them anything in this chat yet.", isError: true)
    }

    private static func cards(in reply: String) -> [Card.ID] {
        let fields = (try? JSONDecoder().decode(Value.self, from: Data(reply.utf8)))?.objectValue
        return (fields?["card_ids"]?.arrayValue ?? []).compactMap { $0.stringValue.flatMap(UUID.init) }
    }

    /// Waits for the learner to decide.
    private func ask(_ things: [String]) async -> Bool {
        question = Question(things: things)
        return await withCheckedContinuation { decision = $0 }
    }

    // MARK: Done

    /// Puts the answer among the messages.
    private func finish() {
        if !reply.isEmpty || !notes.isEmpty || !plan.isEmpty {
            chat.messages.append(.init(
                sender: .tutor, text: reply, date: tutor?.now() ?? .now, notes: notes, sources: sources, suggestions: suggestions, plan: plan, usage: usage, changes: changes
            ))
        } else if !changes.isEmpty, let index = lastQuestion {
            chat.messages[index].left = LibraryChange.combined(chat.messages[index].left + changes)
        }
        (changes, usage) = ([], nil)
        if !plan.isEmpty { chat.isPlanSeen = nil }
        let made = newCards
        (state, reply, notes, activity) = (.idle, "", [], nil)
        (toolsUsed, offer) = ([], nil)
        (plan, sources, suggestions, newCards) = ([], [], nil, [])
        save()
        if !made.isEmpty, let message = chat.messages.last?.id { Task { await lookForDuplicates(among: made, from: message) } }
    }

    private func fail(_ error: any Error) {
        // What was said before it is written again, but what was done isn't done again.
        if !toolsUsed.isEmpty { chat.steps.append(ClaudeSteps.step("", tools: toolsUsed, isWhole: false)) }
        toolsUsed = []
        if error as? Gemini.Failure == .cutOff { countUnfinished() }
        asked = nil
        if let problem = error as? ClaudeCode.Failure { offer = problem == .video ? .geminiForVideo : .gemini }
        (state, reply, activity) = (.failed(error.localizedDescription), "", nil)
        save()
    }

    private func save() { tutor?.store.chats.save(chat) }

    // MARK: Duplicates

    /// Compares each new card with the rest of its deck, and with the most alike in any deck, as there can be thousands. The
    /// learner decides what to do about those that match.
    private func lookForDuplicates(among ids: [Card.ID], from message: TutorChat.Message.ID) async {
        guard let tutor else { return }
        guard tutor.duplicates.isAvailable() else {
            guard let index = chat.messages.firstIndex(where: { $0.id == message }) else { return }
            chat.messages[index].notes.append(.init(symbol: "square.on.square.dashed", text: "Not checked for duplicates, as Apple Intelligence is off"))
            return save()
        }
        beingCompared.append(message)
        defer { beingCompared.removeAll { $0 == message } }
        let cards = tutor.store.decks.flatMap(\.cards).filter { !$0.isBlank }
        let search = await Task.detached { KnowledgeSearch(topics: [], cards: cards) }.value
        for (index, id) in ids.enumerated() {
            guard let card = tutor.store.card(id), let deck = tutor.store.deck(containing: id) else { continue }
            // Of two new ones, only the second is a duplicate.
            let later = Set(ids[index...]), others = deck.cards.filter { !later.contains($0.id) && !$0.isBlank }
            let near = await Task.detached { search.mostLike(card, among: { !later.contains($0) }, most: DuplicateFinder.near) }.value
            guard let other = await tutor.duplicates.match(for: card, near: near.compactMap(tutor.store.card), in: others), tutor.store.card(id) != nil, tutor.store.card(other) != nil else { continue }
            // There may be another answer by now.
            let isThere = chat.messages.contains { $0.id == message }
            chat.duplicates = (chat.duplicates ?? []) + [.init(card: id, other: other, message: isThere ? message : nil)]
            save()
        }
    }

    /// Two cards to choose from.
    struct Pair: Identifiable {
        let id: Card.ID
        let new: Card, old: Card
        /// The decks they're in, if it isn't the same one.
        let decks: (new: String, old: String)?
        let message: TutorChat.Message.ID?
    }

    /// Those that are still there to choose from.
    var duplicates: [Pair] {
        (chat.duplicates ?? []).compactMap { pair in
            guard let store = tutor?.store, let new = store.card(pair.card), let old = store.card(pair.other),
                  let newDeck = store.deck(containing: new.id), let oldDeck = store.deck(containing: old.id) else { return nil }
            return Pair(id: pair.id, new: new, old: old, decks: newDeck.id == oldDeck.id ? nil : (newDeck.title, oldDeck.title), message: pair.message)
        }
    }

    func settle(duplicate id: Card.ID, deleting isDeleted: Bool) {
        chat.duplicates?.removeAll { $0.id == id }
        if isDeleted { tutor?.store.deleteCard(id) }
        save()
    }

    // MARK: Sources

    private func takeSources(from turn: Gemini.Turn) {
        for step in turn.steps.compactMap(\.objectValue) {
            if step["type"] == "google_search_result" {
                suggestions = (step["result"]?.arrayValue ?? []).compactMap { $0.objectValue?["search_suggestions"]?.stringValue }.last ?? suggestions
            }
            for note in (step["content"]?.arrayValue ?? []).flatMap({ $0.objectValue?["annotations"]?.arrayValue ?? [] }).compactMap(\.objectValue) {
                guard note["type"] == "url_citation", let url = note["url"]?.stringValue.flatMap(URL.init), ["http", "https"].contains(url.scheme) else { continue }
                if !sources.contains(where: { $0.url == url }) { sources.append(.init(title: note["title"]?.stringValue ?? url.host() ?? "", url: url)) }
            }
        }
    }

    /// Where a real link can come from: what the learner has written, and the card it was told about.
    private func known(_ store: LibraryStore) -> String {
        let card = Set([chat.cardID, chat.told?.card].compactMap(\.self)).compactMap(store.card).flatMap { $0.front + $0.back }
        return (chat.messages.filter { $0.sender == .you }.map(\.text) + card.map(\.text.string) + card.compactMap(\.video).map(\.link.absoluteString)).joined(separator: "\n")
    }

    // MARK: Images and videos

    private static func video(_ video: Video) -> Value { ["type": "video", "uri": .string("https://www.youtube.com/watch?v=\(video.id)")] }

    private static func isVideo(_ part: Value) -> Bool { part.objectValue?["type"] == "video" }

    private static func hasVideo(_ step: Value) -> Bool { (step.objectValue?["content"]?.arrayValue ?? []).contains(where: isVideo) }

    private var hasVideo: Bool { chat.steps.contains(where: Self.hasVideo) }

    private static func withoutVideos(_ step: Value) -> Value {
        guard var fields = step.objectValue, let content = fields["content"]?.arrayValue, content.contains(where: isVideo) else { return step }
        fields["content"] = .array(content.map { isVideo($0) ? Gemini.text("<app>\nThe video couldn't be opened.\n</app>") : $0 })
        return .object(fields)
    }

    /// Only the file's name is kept in the steps.
    static func image(_ picture: Picture) -> Value { ["type": "image", "file": .string(picture.file)] }

    /// The steps as they're sent, with the images in them. One whose file is gone is left out.
    static func withImages(_ steps: [Value], from pictures: PictureStore) -> [Value] {
        steps.map { step in
            guard var fields = step.objectValue, fields["type"] == "user_input", let content = fields["content"]?.arrayValue else { return step }
            fields["content"] = .array(content.compactMap { part in
                guard let file = part.objectValue?["file"]?.stringValue else { return part }
                guard let image = pictures.toSend(file) else { return nil }
                return ["type": "image", "data": .string(image.data.base64EncodedString()), "mime_type": .string(image.type)]
            })
            return .object(fields)
        }
    }
}
