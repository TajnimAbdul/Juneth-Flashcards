import Foundation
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
    @ObservationIgnored let now: () -> Date

    /// The chat in the panel.
    private(set) var conversation: Conversation
    /// Those that have been open since the app was, so that an answer can be finished in one that's been left.
    @ObservationIgnored private var open: [TutorChat.ID: Conversation] = [:]

    init(store: LibraryStore, key: TutorKey, settings: UserDefaults = .standard, gemini: Gemini = Gemini(), now: @escaping () -> Date = { .now }) {
        (self.store, self.key, self.settings, self.gemini, self.now) = (store, key, settings, gemini, now)
        spending = TutorSpending(settings: settings)
        conversation = Conversation(TutorChat(title: "", model: "", startedOn: now()))
        conversation.tutor = self
        store.chats.trim { !isToday($0) }
    }

    // MARK: Which chat

    /// Brings up a card's chat, or the home screen's for `nil`. It carries on on the day it was started, and the next day
    /// there's a new one.
    func follow(_ card: Card.ID?) {
        // Already there.
        guard conversation.chat.cardID != card || !isToday(conversation.chat) || conversation.chat.model.isEmpty else { return }
        let today = store.chats.all.first { $0.cardID == card && isToday($0) }
        show(today ?? fresh(card))
    }

    func startNew() { show(fresh(conversation.chat.cardID)) }

    /// Opens an earlier one, to be read again.
    func show(_ chat: TutorChat) {
        let next = open[chat.id] ?? Conversation(chat)
        next.tutor = self
        open[chat.id] = next
        // One that nothing was written in isn't kept.
        if conversation.chat.messages.isEmpty { open[conversation.chat.id] = nil }
        conversation = next
    }

    private func fresh(_ card: Card.ID?) -> TutorChat {
        // One that's still empty will do.
        if conversation.chat.messages.isEmpty, conversation.chat.cardID == card, !conversation.chat.model.isEmpty { return conversation.chat }
        return TutorChat(cardID: card, title: card.flatMap(store.card)?.title ?? "New chat", model: TutorModel.current(in: settings).rawValue, startedOn: now())
    }

    private func isToday(_ chat: TutorChat) -> Bool {
        let calendar = Calendar.current
        return calendar.studyDay(for: chat.lastOn) == calendar.studyDay(for: now())
    }

    /// Whether more can be written in a chat. An earlier one is only to be read.
    func canCarryOn(_ chat: TutorChat) -> Bool { isToday(chat) }

    func delete(_ chat: TutorChat) {
        open[chat.id]?.stop()
        open[chat.id] = nil
        store.chats.delete(chat.id)
        if conversation.chat.id == chat.id { show(fresh(chat.cardID)) }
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
    /// What the tutor is doing in the app right now.
    private(set) var activity: String?
    /// What the learner has to decide on before the tutor goes on.
    private(set) var question: Question?

    struct Question: Identifiable, Equatable {
        let id = UUID()
        /// What would be deleted.
        let things: [String]
    }

    // What the learner hasn't sent yet.
    var draft = ""
    var draftQuote: String?
    var draftPictures: [Picture] = []

    @ObservationIgnored weak var tutor: Tutor?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var decision: CheckedContinuation<Bool, Never>?
    /// How often the tutor can use its tools for one answer.
    private static let mostRounds = 30

    var id: TutorChat.ID { chat.id }
    var isAnswering: Bool { state == .thinking || state == .writing }
    var canSend: Bool { !isAnswering && !(TutorPrompt.isBlank(draft) && draftPictures.isEmpty) }

    init(_ chat: TutorChat) { self.chat = chat }

    // MARK: Asking

    /// Sends what's been written.
    func send(hasSeenAnswer: Bool) {
        guard canSend else { return }
        let message = TutorChat.Message(
            sender: .you, text: draft.trimmingCharacters(in: .whitespacesAndNewlines), date: tutor?.now() ?? .now,
            quote: draftQuote, pictures: draftPictures
        )
        (draft, draftQuote, draftPictures) = ("", nil, [])
        ask(message, hasSeenAnswer: hasSeenAnswer)
    }

    private func ask(_ message: TutorChat.Message, hasSeenAnswer: Bool) {
        guard let tutor else { return }
        // What was done before something went wrong still has to be there to see.
        if !notes.isEmpty { finish() }
        let card = chat.cardID.flatMap(tutor.store.card)
        var content: [Value] = []
        if chat.steps.isEmpty {
            content.append(Gemini.text(TutorRules.opening(card, chat.cardID.flatMap(tutor.store.deck(containing:)), prerequisites: card.flatMap { MemoryTools.prerequisites(of: $0, in: tutor.store) }, hasSeenAnswer: hasSeenAnswer, on: tutor.now())))
            content += (card.map { $0.front + $0.back } ?? []).compactMap(\.picture).map(Self.image)
        } else if let news = TutorRules.news(card, since: chat.told, hasSeenAnswer: hasSeenAnswer) {
            content.append(Gemini.text(news))
        }
        // Once seen, always seen.
        chat.told = card.map { .init(hasSeenAnswer: hasSeenAnswer || (chat.told?.hasSeenAnswer ?? false), revision: $0.revision) }
        content += message.pictures.map(Self.image)
        let quote = message.quote.map { "About this part of your answer:\n> \($0.replacingOccurrences(of: "\n", with: "\n> "))\n\n" } ?? ""
        content.append(Gemini.text(quote + (message.text.isEmpty ? "(Only a picture.)" : message.text)))

        if chat.messages.isEmpty, chat.cardID == nil { chat.title = Self.title(message.text) }
        chat.messages.append(message)
        chat.steps.append(Gemini.input(content))
        save()
        run()
    }

    /// Asks again after something went wrong.
    func tryAgain() {
        guard case .failed = state else { return }
        run()
    }

    /// Keeps what was written so far.
    func stop() {
        task?.cancel()
        task = nil
        decide(false)
        guard isAnswering else { return }
        if !reply.isEmpty || !notes.isEmpty {
            // Gemini only takes back its own steps whole, so it's told in words.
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
        (state, reply) = (.thinking, "")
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

    /// Asks Gemini, and does what it asks for in the app, until it has nothing more to ask for.
    private func answer() async throws {
        guard let tutor else { return }
        guard let key = try await tutor.key.readForUse() else {
            throw Gemini.Failure.other("Add your Gemini API key in the settings first.")
        }
        for _ in 0..<Self.mostRounds {
            let turn = try await round(tutor, key)
            let calls = turn.steps.compactMap(\.objectValue).filter { $0["type"] == "function_call" }
            guard !calls.isEmpty else {
                chat.steps += turn.steps
                if turn.isCutShort { reply += "\n\n*The answer was too long, and stops here.*" }
                guard !reply.isEmpty || !notes.isEmpty else { throw Gemini.Failure.other("Gemini didn't say anything. Try again.") }
                return finish()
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

    /// One request and what comes back.
    private func round(_ tutor: Tutor, _ key: String) async throws -> Gemini.Turn {
        let date = tutor.now()
        if let limit = tutor.spending.reachedLimit(on: date) {
            throw Gemini.Failure.other("You've reached your limit of $\(Int(limit)) for \(date.formatted(.dateTime.month(.wide))). You can change it in the settings.")
        }
        let model = TutorModel(rawValue: chat.model) ?? .standard
        let request = Gemini.Request(
            model: model.rawValue,
            instructions: TutorRules.instructions(TutorPrompt.current(in: tutor.settings)),
            steps: Self.withImages(chat.steps, from: tutor.store.pictures),
            tools: TutorTools.all
        )
        // What it says after using a tool is a paragraph of its own.
        var isApart = reply.isEmpty, result: Gemini.Turn?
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
                result = turn
            }
        }
        try Task.checkCancellation()
        guard let result else { throw Gemini.Failure.cutOff }
        return result
    }

    // MARK: Using the app

    private func use(_ tutor: Tutor, _ calls: [[String: Value]]) async -> [Value] {
        let tools = TutorTools(store: tutor.store)
        let wanted = calls.map { ToolCall(tool: $0["name"]?.stringValue ?? "", arguments: $0["arguments"]?.objectValue ?? [:]) }
        // Asked about all at once. One that isn't there is left to the tool to refuse.
        let things = wanted.filter(TutorTools.isDeletion).compactMap(tools.target)
        let mayDelete = things.isEmpty ? true : await ask(things)
        var results: [Value] = []
        for (call, step) in zip(wanted, calls) {
            if Task.isCancelled { break }
            activity = TutorTools.activity(call.tool)
            let result = TutorTools.isDeletion(call) && !mayDelete
                ? TutorTools.Result(text: "The learner said no, so nothing was deleted.", isError: true) : tools.run(call)
            if let note = result.note { notes.append(note) }
            results.append([
                "type": "function_result", "name": .string(call.tool), "call_id": step["id"] ?? "", "is_error": .bool(result.isError),
                "result": [Gemini.text(result.text)]
            ])
        }
        // It knows what it has just written on the card.
        if let card = chat.cardID.flatMap(tutor.store.card) { chat.told?.revision = card.revision }
        if state == .writing { state = .thinking }
        return results
    }

    /// Waits for the learner to decide.
    private func ask(_ things: [String]) async -> Bool {
        question = Question(things: things)
        return await withCheckedContinuation { decision = $0 }
    }

    // MARK: Done

    /// Puts the answer among the messages.
    private func finish() {
        if !reply.isEmpty || !notes.isEmpty { chat.messages.append(.init(sender: .tutor, text: reply, date: tutor?.now() ?? .now, notes: notes)) }
        (state, reply, notes, activity) = (.idle, "", [], nil)
        save()
    }

    private func fail(_ error: any Error) {
        // What was said before it is written again, but what was done isn't done again.
        (state, reply, activity) = (.failed(error.localizedDescription), "", nil)
        save()
    }

    private func save() { tutor?.store.chats.save(chat) }

    // MARK: Images

    /// Only the file's name is kept in the steps.
    private static func image(_ picture: Picture) -> Value { ["type": "image", "file": .string(picture.file)] }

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
