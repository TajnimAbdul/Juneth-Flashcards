import SwiftUI

/// What the home screen lets the menu bar do. Missing during a study session.
struct HomeActions {
    let addCard: () -> Void
    let createDeck: () -> Void
}

extension FocusedValues {
    @Entry var homeActions: HomeActions?
}

/// Menu bar versions of the home screen's + and settings menus.
struct AppCommands: Commands {
    let store: LibraryStore

    @FocusedValue(\.homeActions) private var home
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Deck") { home?.createDeck() }
                .keyboardShortcut("n")
                .disabled(home == nil)
            Button("Add Card to Deck") { home?.addCard() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(home == nil)
            Divider()
            if store.isReviewFinished {
                Button("Restore Review", action: store.restoreReview).disabled(home == nil)
            } else {
                Button("Finish Review", action: store.finishReview).disabled(home == nil)
            }
        }
        CommandGroup(before: .toolbar) {
            Picker("Appearance", selection: $appearance) {
                Text("System").tag(Appearance.system)
                Text("Light").tag(Appearance.light)
                Text("Dark").tag(Appearance.dark)
            }
        }
    }
}
