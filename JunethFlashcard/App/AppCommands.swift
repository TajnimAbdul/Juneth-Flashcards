import SwiftUI

/// What the home screen lets the menu bar do. Missing during a study session.
struct HomeActions {
    /// `nil` inside the bin.
    let createDeck: (() -> Void)?
    /// `nil` inside a folder, as folders don't go in one another.
    let addFolder: (() -> Void)?
    let restoreFromBackup: () -> Void
}

/// What the study screen lets the menu bar do. Missing on the home screen.
struct StudyActions {
    let isFocused: Bool
    let toggleFocus: () -> Void
}

extension FocusedValues {
    @Entry var homeActions: HomeActions?
    @Entry var studyActions: StudyActions?
}

/// Menu bar versions of the home screen's + and settings menus, and of the study screen's focus button.
struct AppCommands: Commands {
    let store: LibraryStore

    @FocusedValue(\.homeActions) private var home
    @FocusedValue(\.studyActions) private var study
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Deck") { home?.createDeck?() }
                .keyboardShortcut("n")
                .disabled(home?.createDeck == nil)
            Button("New Folder") { home?.addFolder?() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(home?.addFolder == nil)
            Divider()
            if store.isReviewFinished {
                Button("Restore Review", action: store.restoreReview)
                    .disabled(home == nil || !store.canRestoreReview)
            } else {
                Button("Finish Review", action: store.finishReview).disabled(home == nil)
            }
            NewCardLimitPicker(store: store).labelStyle(.titleOnly)
            Divider()
            Button("Restore from Backup…") { home?.restoreFromBackup() }.disabled(home == nil)
        }
        CommandGroup(before: .toolbar) {
            Button(study?.isFocused == true ? "Exit Focus Mode" : "Enter Focus Mode") { study?.toggleFocus() }
                .keyboardShortcut(".")
                .disabled(study == nil)
            Picker("Appearance", selection: $appearance) {
                Text("System").tag(Appearance.system)
                Text("Light").tag(Appearance.light)
                Text("Dark").tag(Appearance.dark)
            }
        }
    }
}
