import SwiftUI

extension EnvironmentValues {
    /// True for the screen that the settings are over, which leaves the menu bar's commands to them.
    @Entry var isUnderSettings = false
}

/// Switches between the home screen and a study session, with the settings over either.
struct RootView: View {
    @Binding var isShowingSettings: Bool

    @Environment(LibraryStore.self) private var store
    @Environment(\.tutor) private var tutor
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @State private var session: StudySession?
    /// The card that the settings start at, which is the tutor's when they're opened from its chat.
    @State private var settingsSection = SettingsSection.general
    /// True once the settings have come up. What's under them can't be used then, which dims it, so not while it still shows.
    @State private var isCovered = false
    private static let fade = 0.26

    var body: some View {
        ZStack {
            Group {
                if let session {
                    StudyView(session: session) { self.session = nil }
                        .id(session.id)
                        .transition(.opacity)
                } else {
                    HomeView(studyToday: studyToday, study: study) { isShowingSettings = true }
                        .transition(.opacity)
                }
            }
            // Over the rest, which stays as it was, so a session goes on where it was left.
            .environment(\.isUnderSettings, isShowingSettings)
            .disabled(isCovered)
            // It has menus and drags of its own. A shape over all of the settings would stop them too, but in the title bar,
            // macOS then keeps the clicks on the settings' buttons.
            .allowsHitTesting(!isShowingSettings)
            .accessibilityHidden(isShowingSettings)

            if isShowingSettings {
                SettingsView(key: tutor?.key ?? .shared, isStudying: session != nil, start: settingsSection) {
                    (isShowingSettings, settingsSection) = (false, .general)
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .animation(.easeOut(duration: Self.fade), value: session?.id)
        .animation(.easeOut(duration: Self.fade), value: isShowingSettings)
        // Or what's typed would still go to a field under them.
        .onChange(of: isShowingSettings) { if isShowingSettings { NSApp.keyWindow?.makeFirstResponder(nil) } }
        .task(id: isShowingSettings) {
            if isShowingSettings { try? await Task.sleep(for: .seconds(Self.fade)) }
            guard !Task.isCancelled else { return }
            var atOnce = Transaction()
            atOnce.disablesAnimations = true
            withTransaction(atOnce) { isCovered = isShowingSettings }
        }
        .preferredColorScheme(appearance.colorScheme)
        .environment(\.youTube, .shared)
        .environment(\.pictures, store.pictures)
        .environment(\.showTutorSettings) { (settingsSection, isShowingSettings) = (.tutor, true) }
        .task { await store.followDays() }
    }

    private func studyToday(startingAt card: Card.ID?) {
        let cards = store.dueCards.map(\.id)
        guard !cards.isEmpty else { return }
        session = StudySession(cards: cards, startingAt: card)
    }

    private func study(_ deck: Deck, startingAt card: Card.ID?) {
        session = StudySession(cards: deck.cards.map(\.id), startingAt: card, deckID: deck.id)
    }
}
