import SwiftUI

/// Switches between the home screen and a study session.
struct RootView: View {
    @Binding var isShowingSettings: Bool

    @Environment(LibraryStore.self) private var store
    @Environment(\.tutor) private var tutor
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @State private var session: StudySession?
    /// Opened from the tutor, the settings start at its section.
    @State private var isAboutTutor = false

    var body: some View {
        // Read here, as the sheet would otherwise be made with what it was before.
        let isAboutTutor = isAboutTutor
        ZStack {
            if let session {
                StudyView(session: session) { self.session = nil }
                    .id(session.id)
                    .transition(.opacity)
            } else {
                HomeView(studyToday: studyToday, study: study) { isShowingSettings = true }
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.26), value: session?.id)
        .sheet(isPresented: $isShowingSettings, onDismiss: { self.isAboutTutor = false }) {
            SettingsView(key: tutor?.key ?? .shared, isStudying: session != nil, startsAtTutor: isAboutTutor)
        }
        .preferredColorScheme(appearance.colorScheme)
        .environment(\.youTube, .shared)
        .environment(\.pictures, store.pictures)
        .environment(\.showTutorSettings) { (self.isAboutTutor, isShowingSettings) = (true, true) }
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
