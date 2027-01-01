import AppKit
import Observation

/// What `/` offers in the box where the learner writes to the tutor, in the order it's shown.
nonisolated enum ChatCommand: Hashable, Sendable {
    /// Has a list of its own, behind an arrow.
    enum Group: Hashable, Sendable {
        case context, thinking, anthropic, google

        var name: String {
            switch self {
            case .context: "Context"
            case .thinking: "Thinking"
            case .anthropic: "Anthropic"
            case .google: "Google"
            }
        }
    }

    case usage, file
    case group(Group)
    /// Goes back to the whole menu from a group's list.
    case back(Group)
    case context(ContextChoice)
    case model(TutorModel)
    case level(ThinkingLevel)
    /// Goes in the message, as in the menu on a card.
    case write(EditorCommand)

    private static let writing: [EditorCommand] = [.code, .equation, .inlineCode, .inlineEquation]

    /// Before anything is typed. A group with nothing in it isn't there.
    static func start(_ models: [TutorModel], _ levels: [ThinkingLevel] = [], _ contexts: [ContextChoice] = []) -> [ChatCommand] {
        [.usage, .file] + (contexts.isEmpty ? [] : [.group(.context)]) + (levels.isEmpty ? [] : [.group(.thinking)])
            + (models.contains(where: \.isClaude) ? [.group(.anthropic)] : []) + (models.contains { !$0.isClaude } ? [.group(.google)] : [])
            + writing.map(ChatCommand.write)
    }

    static func list(of group: Group, _ models: [TutorModel], _ levels: [ThinkingLevel] = [], _ contexts: [ContextChoice] = []) -> [ChatCommand] {
        let list = switch group {
        case .context: contexts.map(ChatCommand.context)
        case .thinking: levels.map(ChatCommand.level)
        case .anthropic, .google: models.filter { $0.isClaude == (group == .anthropic) }.map(ChatCommand.model)
        }
        return [.back(group)] + list
    }

    /// A model's is without its version, which only the tutor knows.
    var name: String {
        switch self {
        case .usage: "Usage"
        case .file: "File"
        case .group(let group), .back(let group): group.name
        case .context(let choice): choice.name
        case .model(let model): model.name
        case .level(let level): level.name
        case .write(let command): command.name
        }
    }

    /// `nil` for a model, which has a `ModelLogo`, and for a level.
    var symbol: String? {
        switch self {
        case .usage: "gauge.with.dots.needle.33percent"
        case .file: "paperclip"
        case .group(.context): "text.viewfinder"
        case .context(let choice): choice.symbol
        case .group(.thinking): "brain"
        // As in the logos: one names its models after music, and the other after elements.
        case .group(.anthropic): "music.note"
        case .group(.google): "atom"
        case .back: "chevron.left"
        case .write(let command): command.symbol
        case .model, .level: nil
        }
    }

    /// Other words people try.
    private var aliases: [String] {
        switch self {
        case .usage: ["cost", "credits", "spending", "limit"]
        case .file: ["picture", "image", "photo", "attach"]
        case .group(.context): ["about"]
        case .context(let choice): choice.aliases
        case .group(.thinking): ["effort", "level", "reasoning"]
        case .group, .back: []
        // Without the "Gemini" or "Claude" that they start with.
        case .model(let model): ["model"] + model.name.lowercased().split(separator: " ").dropFirst().map(String.init)
        case .level: []
        // `EditorCommand` has its own.
        case .write: []
        }
    }

    /// Commands whose names start with what was typed, then those known by another word that does. What's in a group is
    /// found without opening it.
    /// - Parameter name: What a model is called, with its version.
    static func matching(
        _ query: String, models: [TutorModel] = TutorModel.gemini, levels: [ThinkingLevel] = [], contexts: [ContextChoice] = [],
        name: (TutorModel) -> String = { $0.name(as: nil) }
    ) -> [ChatCommand] {
        let query = query.lowercased(), start = start(models, levels, contexts)
        guard !query.isEmpty else { return start }
        let all = start.filter { if case .write = $0 { false } else { true } }
            + contexts.map(ChatCommand.context) + models.map(ChatCommand.model) + levels.map(ChatCommand.level)
        let named = all.filter { command in
            if case .model(let model) = command, name(model).lowercased().hasPrefix(query) { return true }
            return command.name.lowercased().hasPrefix(query)
        }
        return named + all.filter { command in !named.contains(command) && command.aliases.contains { $0.hasPrefix(query) } }
            + EditorCommand.matching(query, among: writing).map(ChatCommand.write)
    }
}

/// The `/` menu over the box. The keyboard stays in the text, where what's typed after the `/` narrows it.
@Observable
final class ChatCommands {
    /// Empty while it's closed.
    private(set) var commands: [ChatCommand] = []
    private(set) var selected = 0
    /// Where the `/` is. It stays while nothing matches, so the menu is back once enough has been deleted.
    @ObservationIgnored private var start: Int?
    @ObservationIgnored weak var field: NSTextView?
    /// Whose list is open.
    @ObservationIgnored private var group: ChatCommand.Group?
    /// Those that can be switched to.
    @ObservationIgnored var models = TutorModel.gemini
    @ObservationIgnored var levels: [ThinkingLevel] = []
    @ObservationIgnored var contexts: [ContextChoice] = []
    /// What a model is called.
    @ObservationIgnored var name: (TutorModel) -> String = { $0.name(as: nil) }

    var isOpen: Bool { !commands.isEmpty }

    /// After something was typed or deleted. A `/` only opens it at the start of a word, as in "and/or" it's just a letter.
    func textChanged() {
        guard let field else { return }
        // There, it's only a sign.
        if (field as? Composer.Field)?.isInCode == true { return close() }
        let text = field.string as NSString, caret = field.selectedRange().location
        if caret > 0, caret <= text.length, text.character(at: caret - 1) == 0x2F, caret == 1 || Self.isBlank(text.character(at: caret - 2)) { start = caret - 1 }
        follow()
    }

    /// Narrows it to what's between the `/` and the caret, and closes it when the caret isn't after the `/`.
    func follow() {
        guard let start else { return }
        guard let field, let query = query(in: field, after: start) else { return close() }
        // Anything typed looks through all of them, and once it's deleted, the open list is back.
        let matches = query.isEmpty && group != nil ? ChatCommand.list(of: group!, models, levels, contexts) : ChatCommand.matching(query, models: models, levels: levels, contexts: contexts, name: name)
        guard matches != commands else { return }
        (commands, selected) = (matches, 0)
        announce()
    }

    private func query(in field: NSTextView, after start: Int) -> String? {
        let text = field.string as NSString, selection = field.selectedRange()
        guard selection.length == 0, selection.location > start, selection.location <= text.length, text.character(at: start) == 0x2F else { return nil }
        return text.substring(with: NSRange(location: start + 1, length: selection.location - start - 1))
    }

    private static func isBlank(_ letter: unichar) -> Bool { Unicode.Scalar(letter).map(CharacterSet.whitespacesAndNewlines.contains) ?? false }

    /// Shows a group's list in place of the menu.
    /// - Parameter current: What's in use, which is where it starts.
    func open(_ group: ChatCommand.Group, at current: ChatCommand? = nil) {
        forgetQuery()
        self.group = group
        commands = ChatCommand.list(of: group, models, levels, contexts)
        selected = current.flatMap(commands.firstIndex) ?? min(1, commands.count - 1)
        announce()
    }

    /// From a group's list to the whole menu. `false` if none is open.
    @discardableResult func goBack() -> Bool {
        guard isOpen, let group, commands.first == .back(group) else { return false }
        self.group = nil
        commands = ChatCommand.start(models, levels, contexts)
        selected = commands.firstIndex(of: .group(group)) ?? 0
        announce()
        return true
    }

    /// What was typed after the `/` has done its work.
    private func forgetQuery() {
        guard let field, let start else { return }
        let end = field.selectedRange().location
        group = nil
        if end > start + 1 { field.insertText("", replacementRange: NSRange(location: start + 1, length: end - start - 1)) }
    }

    func close() {
        (start, group) = (nil, nil)
        if isOpen { commands = [] }
    }

    func highlight(_ index: Int) {
        if selected != index { selected = index }
    }

    func move(by step: Int) {
        guard isOpen else { return }
        highlight((selected + step + commands.count) % commands.count)
        announce()
    }

    /// Closes it, and takes what was typed for it out of the text again.
    func take() {
        guard let field, let start else { return close() }
        let end = field.selectedRange().location
        close()
        guard end > start else { return }
        field.insertText("", replacementRange: NSRange(location: start, length: end - start))
        // What's before it can end in a `/` too.
        close()
    }

    /// The keyboard stays in the text, so VoiceOver wouldn't notice the menu by itself.
    private func announce() {
        if isOpen { Announcement.post("\(spoken(commands[selected])), \(selected + 1) of \(commands.count)") }
    }

    private func spoken(_ command: ChatCommand) -> String {
        switch command {
        case .model(let model): name(model)
        case .back(let group): "Back from \(group.name)"
        default: command.name
        }
    }
}
