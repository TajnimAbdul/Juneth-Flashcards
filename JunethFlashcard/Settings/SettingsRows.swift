import SwiftUI

extension EnvironmentValues {
    @Entry var settingsLook = SettingsLook()
}

/// The colours and font of what's on a settings card, which are the deck's.
struct SettingsLook {
    var ink = Color.ink
    var muted = Color.inkMuted
    var line = Color.hairline
    var hoverLight = Color.hoverLight
    var face: Typeface?
    /// The app's own, for a sheet that's opened from the card.
    var appScheme = ColorScheme.light

    init() {}

    init(_ palette: CardPalette, _ face: Typeface, appScheme: ColorScheme) {
        (ink, muted, line, hoverLight) = (palette.ink, palette.muted, palette.border, palette.hoverLight)
        (self.face, self.appScheme) = (face, appScheme)
    }
}

/// True while something on a settings card is being typed in, when Space is a letter.
struct IsTypingSetting: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

private extension View {
    /// As `quietCapsule`, in the card's colours.
    func settingCapsule() -> some View { modifier(SettingCapsule()) }
}

private struct SettingCapsule: ViewModifier {
    @Environment(\.settingsLook) private var look
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .textStyle(.label.face(look.face))
            .foregroundStyle(look.ink)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(height: 28)
            .lightsUp(in: .capsule, look.hoverLight)
            .background(look.ink.opacity(0.08), in: .capsule)
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// A setting's name and what it does, with its control at the end of the line. Every one but the first in a section has a line above.
private struct SettingRow<Control: View>: View {
    let title: String
    var detail: String?
    var isFirst = false
    /// Shows the same dot as the button that opens the settings.
    var hasProblem = false
    @ViewBuilder let control: Control
    @Environment(\.settingsLook) private var look

    var body: some View {
        HStack(spacing: Spacing.lg) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Spacing.sm) {
                    Text(title).textStyle(.labelLarge.face(look.face)).foregroundStyle(look.ink)
                    if hasProblem { Circle().fill(Color.hard).frame(width: 8, height: 8).accessibilityHidden(true) }
                }
                if let detail {
                    Text(detail)
                        .textStyle(.bodySmall.face(look.face))
                        .foregroundStyle(look.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            control
        }
        .padding(.vertical, Spacing.md)
        .overlay(alignment: .top) { if !isFirst { Rectangle().fill(look.line).frame(height: 1) } }
    }
}

/// A capsule with what's chosen on it, which opens a menu of the choices.
private struct ChoiceMenu<Choice: Hashable>: View {
    let name: String
    let choices: [Choice]
    @Binding var choice: Choice
    let title: (Choice) -> String
    @Environment(\.settingsLook) private var look

    var body: some View {
        Menu {
            Picker(name, selection: $choice) {
                ForEach(choices, id: \.self) { Text(title($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Text(title(choice))
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).accessibilityHidden(true)
            }
            .settingCapsule()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(name)
        .accessibilityValue(title(choice))
    }
}

struct GeneralSettings: View {
    @Environment(\.settingsLook) private var look
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system

    var body: some View {
        SettingRow(title: "Appearance", detail: "System follows your Mac.", isFirst: true) {
            HStack(spacing: 2) {
                ForEach(Appearance.allCases, id: \.self) { option in
                    let isChosen = option == appearance
                    Button { appearance = option } label: {
                        Text(option.name)
                            .textStyle(.label.face(look.face))
                            .foregroundStyle(look.ink)
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .lightsUp(in: .capsule, look.hoverLight)
                            .background(look.ink.opacity(isChosen ? 0.14 : 0), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .padding(2)
            .background(look.ink.opacity(0.06), in: .capsule)
        }
    }
}

struct StudySettings: View {
    let isStudying: Bool
    let close: () -> Void

    @Environment(LibraryStore.self) private var store
    /// Finishing the review early is only for trying things out, so it's hidden until the Option key is held.
    @State private var isOptionHeld = false

    var body: some View {
        @Bindable var store = store
        SettingRow(title: "New cards a day", detail: "How many cards you've never rated today's review can bring up, across all decks.", isFirst: true) {
            ChoiceMenu(name: "New cards a day", choices: NewCardLimit.choices, choice: $store.newCardLimit) { $0.name }
        }
        .onModifierKeysChanged(mask: .option) { _, keys in isOptionHeld = keys.contains(.option) }
        if store.isReviewFinished || isOptionHeld {
            SettingRow(title: "Today's review", detail: reviewDetail) {
                // What it does shows on the home screen.
                if store.isReviewFinished {
                    Button { store.restoreReview(); close() } label: { Text("Restore").settingCapsule() }
                        .buttonStyle(.plain)
                        .disabled(isStudying || !store.canRestoreReview)
                } else {
                    Button { store.finishReview(); close() } label: { Text("Finish").settingCapsule() }
                        .buttonStyle(.plain)
                        .disabled(isStudying)
                }
            }
        }
    }

    private var reviewDetail: String {
        if isStudying { return "Go back to the home screen to change this." }
        return store.isReviewFinished ? "Bring back the cards you had left." : "Stop for today. Cards you haven't got to stay due."
    }
}

struct BackupSettings: View {
    let isStudying: Bool
    @Environment(\.settingsLook) private var look

    @Environment(LibraryStore.self) private var store
    @State private var isChoosing = false

    private var folder: BackupFolder { store.backupFolder }

    var body: some View {
        Group {
            SettingRow(
                title: "Restore from backup",
                detail: isStudying ? "Go back to the home screen to do this." : "Go back to an earlier day, or bring your library over from another Mac.",
                isFirst: true
            ) { open("Restore…") }
            SettingRow(title: copyTitle, detail: copyDetail, hasProblem: folder.hasProblem) { open(folder.isChosen ? "Change…" : "Choose folder…") }
        }
        .sheet(isPresented: $isChoosing) { BackupPicker().environment(\.colorScheme, look.appScheme) }
    }

    /// Both are on the same sheet.
    private func open(_ title: String) -> some View {
        Button { isChoosing = true } label: { Text(title).settingCapsule() }
            .buttonStyle(.plain)
            .disabled(isStudying)
    }

    private var copyTitle: String {
        if folder.hasProblem { return "Backups aren't being copied" }
        return folder.name.map { "Copied to “\($0)”" } ?? "Keep a copy in iCloud Drive"
    }

    private var copyDetail: String {
        if folder.hasProblem { return "The last copy didn't work. Check that the folder is still there, or choose it again." }
        return folder.isChosen ? "Once a day, and when you quit the app." : "So your cards are safe if this Mac is lost, and can move to a new one."
    }
}

/// The learner's notes in Craft, which the tutor can read once they're connected.
private struct CraftRow: View {
    let craft: Craft
    let hasClaude: Bool
    @Environment(\.settingsLook) private var look

    @State private var link = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        SettingRow(title: "Craft notes", detail: detail) {
            switch craft.state {
            case .connected:
                Button { craft.disconnect() } label: { Text("Disconnect").settingCapsule() }.buttonStyle(.plain)
            case .connecting:
                HStack(spacing: Spacing.sm) {
                    ProgressView().controlSize(.small)
                    Button { craft.cancel() } label: { Text("Cancel").settingCapsule() }.buttonStyle(.plain)
                }
            case .off, .failed:
                HStack(spacing: Spacing.sm) {
                    // It can be a secret, as a link may need no signing in.
                    SecureField("Craft MCP link", text: $link, prompt: Text("Paste your MCP link"))
                        .textFieldStyle(.plain)
                        .labelsHidden()
                        .font(Font(TextStyle.mono.nsFont))
                        .foregroundStyle(look.ink)
                        .padding(.horizontal, 12)
                        .frame(width: 180, height: 28)
                        .background(look.ink.opacity(0.06), in: .capsule)
                        .focused($isTyping)
                        .onSubmit(connect)
                        .accessibilityLabel("Craft MCP link")
                    Button(action: connect) { Text("Connect").settingCapsule() }.buttonStyle(.plain).disabled(TutorPrompt.isBlank(link))
                }
                .fixedSize()
            }
        }
        .preference(key: IsTypingSetting.self, value: isTyping)
    }

    private var detail: String {
        switch craft.state {
        case .off: "Lets the tutor read your notes and make cards from them. In Craft, open Imagine and make an MCP connection."
        case .connecting: "Sign in to Craft in your browser, then come back here."
        case .connected: "Connected. The tutor can read your notes, but not change them. What it reads goes to Google\(hasClaude ? ", or to Anthropic if Claude reads it" : "")."
        case .failed(let problem): problem
        }
    }

    private func connect() {
        guard !TutorPrompt.isBlank(link) else { return }
        craft.connect(link)
        link = ""
    }
}

struct TutorSettings: View {
    let key: TutorKey
    @Environment(\.settingsLook) private var look

    /// `nil` for the standard one.
    @AppStorage(TutorPrompt.storageKey) private var prompt: String?
    @AppStorage(TutorModel.storageKey) private var model: TutorModel?
    /// Zero for none.
    @AppStorage(TutorSpending.limitKey) private var limit = 0.0
    @AppStorage(PlanUsage.storageKey) private var planUsage = PlanUsage.tokens
    @Environment(\.tutor) private var tutor
    @State private var newKey = ""
    @State private var isReplacing = false
    @State private var problem: String?
    @FocusState private var isWriting: Bool
    @FocusState private var isTypingKey: Bool

    private static let keyPage = URL(string: "https://aistudio.google.com/apikey")!

    var body: some View {
        SettingRow(title: "Gemini API key", detail: "From Google AI Studio, for people who are 18 or over. It's only kept in this Mac's Keychain. What you ask, and your cards, go to Google.", isFirst: true) {
            if let ending = key.ending, !isReplacing { saved(ending) } else { field }
        }
        .alert("The key couldn't be changed", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }

        // Without the script, there's no trace of Claude.
        if let tutor, tutor.canHaveClaude {
            @Bindable var tutor = tutor
            SettingRow(title: "Use your Claude plan", detail: "Lets you chat with Claude, and has it work out what to know before a card, so you don't pay for Gemini. It's limited by your plan. Your cards and what you ask go to Anthropic. Only Gemini can watch videos.") {
                Toggle("Use your Claude plan", isOn: $tutor.isClaudeOn).toggleStyle(.switch).labelsHidden()
            }
            if tutor.isClaudeOn {
                SettingRow(title: "Claude usage", detail: "What the three dots under Claude's answers show. The cost is what Anthropic's API would charge. With your plan, you don't pay it.") {
                    ChoiceMenu(name: "Claude usage", choices: PlanUsage.allCases, choice: $planUsage, title: \.name)
                }
            }
        }
        if let tutor { CraftRow(craft: tutor.craft, hasClaude: tutor.hasClaude) }
        let models = tutor?.models ?? [], chosen = TutorModel.chosen(model, from: models)
        SettingRow(
            title: "Default model",
            detail: models.isEmpty ? "Add a Gemini API key to choose one." : "New chats start with it, and you can write / in a chat to change only that one. \(chosen.detail)"
        ) {
            if !models.isEmpty { ChoiceMenu(name: "Default model", choices: models, choice: Binding { chosen } set: { model = $0 }) { tutor?.name(of: $0) ?? $0.name } }
        }
        .task(id: tutor?.hasClaude) { await tutor?.learnModels() }
        SettingRow(title: "Monthly limit", detail: "You've used \((tutor?.spending.spent(in: .now) ?? 0).dollarText) this month, at the paid tier's prices without Google searches. Answers you stop are estimated. The free tier is free.") {
            ChoiceMenu(name: "Monthly limit", choices: TutorSpending.limits, choice: $limit, title: TutorSpending.text)
        }

        VStack(alignment: .leading, spacing: 0) {
            SettingRow(title: "Instructions", detail: "How the tutor should teach you. Changes are saved as you type.") {
                Button { prompt = nil } label: { Text("Reset").settingCapsule() }
                    .buttonStyle(.plain)
                    .disabled(prompt == nil)
                    .help("Go back to the instructions that came with the app")
            }
            editor
        }
    }

    private func saved(_ ending: String) -> some View {
        HStack(spacing: Spacing.sm) {
            Text("••••\(ending)")
                .textStyle(.mono)
                .foregroundStyle(look.muted)
                .accessibilityLabel("Saved, ends in \(ending)")
            Button { isReplacing = true } label: { Text("Replace").settingCapsule() }.buttonStyle(.plain)
            Button { change { try key.remove() } } label: { Text("Remove").settingCapsule() }.buttonStyle(.plain)
        }
        .fixedSize()
    }

    private var field: some View {
        HStack(spacing: Spacing.sm) {
            SecureField("API key", text: $newKey, prompt: Text("Paste your key"))
                .textFieldStyle(.plain)
                .labelsHidden()
                .font(Font(TextStyle.mono.nsFont))
                .foregroundStyle(look.ink)
                .padding(.horizontal, 12)
                .frame(width: 180, height: 28)
                .background(look.ink.opacity(0.06), in: .capsule)
                .focused($isTypingKey)
                .onSubmit(save)
                .accessibilityLabel("API key")
            if TutorPrompt.isBlank(newKey) {
                if key.ending == nil {
                    Link(destination: Self.keyPage) { Text("Get a key").settingCapsule() }
                        .buttonStyle(.plain)
                        .help("Opens Google AI Studio in your browser")
                } else {
                    Button { isReplacing = false } label: { Text("Cancel").settingCapsule() }.buttonStyle(.plain)
                }
            } else {
                Button(action: save) { Text("Save").settingCapsule() }.buttonStyle(.plain)
            }
        }
        .fixedSize()
    }

    private var editor: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.field)
        return TextEditor(text: Binding { prompt ?? TutorPrompt.standard } set: { prompt = $0 == TutorPrompt.standard ? nil : $0 })
            .font(Font(TextStyle.bodySmall.face(look.face).nsFont))
            .lineSpacing(TextStyle.bodySmall.face(look.face).extraLeading)
            .foregroundStyle(look.ink)
            .scrollContentBackground(.hidden)
            .focused($isWriting)
            .padding(.horizontal, Spacing.sm)
            .padding(.vertical, 12)
            // Fits all of the standard ones. The box scrolls inside the card only if the learner writes more.
            .frame(height: 700)
            .background(look.ink.opacity(0.04), in: shape)
            .overlay(shape.strokeBorder(isWriting ? look.muted : look.line))
            .accessibilityLabel("Instructions for the tutor")
            .preference(key: IsTypingSetting.self, value: isWriting || isTypingKey)
            // One that's been cleared would be the standard one anyway.
            .onDisappear { if let prompt, TutorPrompt.isBlank(prompt) { self.prompt = nil } }
    }

    private func save() {
        guard !TutorPrompt.isBlank(newKey) else { return }
        change {
            try key.save(newKey)
            newKey = ""
            isReplacing = false
        }
    }

    private func change(_ change: () throws -> Void) {
        do { try change() } catch { problem = error.localizedDescription }
    }
}
