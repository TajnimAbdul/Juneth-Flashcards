import SwiftUI

/// Switches between the home screen and a study session.
struct RootView: View {
    @Environment(LibraryStore.self) private var store
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @State private var session: StudySession?

    var body: some View {
        ZStack {
            if let session {
                StudyView(session: session) { self.session = nil }
                    .id(session.id)
                    .transition(.opacity)
            } else {
                HomeView(studyToday: studyToday, study: study)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.26), value: session?.id)
        .preferredColorScheme(appearance.colorScheme)
        .task { await store.followDays() }
    }

    /// Studies what's due today, or every card when nothing is left.
    private func studyToday(startingAt card: Card.ID?) {
        let due = store.dueCards
        let cards = (due.isEmpty ? store.decks.flatMap(\.cards) : due).map(\.id)
        guard !cards.isEmpty else { return }
        session = StudySession(cards: cards, startingAt: card)
    }

    private func study(_ deck: Deck) {
        session = StudySession(cards: deck.cards.map(\.id), deckID: deck.id)
    }
}
