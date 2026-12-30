import AppKit
import Observation

/// What `/` offers in the box where the learner writes to the tutor, in the order it's shown.
nonisolated enum ChatCommand: Hashable, Sendable {
    case usage, file
    case model(TutorModel)

    static func all(_ models: [TutorModel]) -> [ChatCommand] { [.usage, .file] + models.map(ChatCommand.model) }

    var name: String {
        switch self {
        case .usage: "Usage"
        case .file: "File"
        case .model(let model): model.name
        }
    }

    /// `nil` for a model, which has a `ModelLogo`.
    var symbol: String? {
        switch self {
        case .usage: "gauge.with.dots.needle.33percent"
        case .file: "paperclip"
        case .model: nil
        }
    }

    /// Other words people try.
    private var aliases: [String] {
        switch self {
        case .usage: ["cost", "credits", "spending", "limit"]
        case .file: ["picture", "image", "photo", "attach"]
        // Without the "Gemini" or "Claude" that they start with.
        case .model(let model): ["model"] + model.name.lowercased().split(separator: " ").dropFirst().map(String.init)
        }
    }

    /// Commands whose names start with what was typed, then those known by another word that does.
    static func matching(_ query: String, models: [TutorModel] = TutorModel.gemini) -> [ChatCommand] {
        let query = query.lowercased(), all = all(models)
        let named = all.filter { $0.name.lowercased().hasPrefix(query) }
        return named + all.filter { command in !named.contains(command) && command.aliases.contains { $0.hasPrefix(query) } }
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
    /// Those that can be switched to.
    @ObservationIgnored var models = TutorModel.gemini

    var isOpen: Bool { !commands.isEmpty }

    /// After something was typed or deleted. A `/` only opens it at the start of a word, as in "and/or" it's just a letter.
    func textChanged() {
        guard let field else { return }
        let text = field.string as NSString, caret = field.selectedRange().location
        if caret > 0, caret <= text.length, text.character(at: caret - 1) == 0x2F, caret == 1 || Self.isBlank(text.character(at: caret - 2)) { start = caret - 1 }
        follow()
    }

    /// Narrows it to what's between the `/` and the caret, and closes it when the caret isn't after the `/`.
    func follow() {
        guard let start else { return }
        guard let field, let query = query(in: field, after: start) else { return close() }
        let matches = ChatCommand.matching(query, models: models)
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

    func close() {
        start = nil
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
        if isOpen { Announcement.post("\(commands[selected].name), \(selected + 1) of \(commands.count)") }
    }
}
