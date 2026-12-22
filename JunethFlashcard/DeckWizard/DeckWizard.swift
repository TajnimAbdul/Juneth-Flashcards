import Foundation
import Observation

/// Walks through creating a deck, or adding cards to one, as a series of two-sided cards.
@Observable
final class DeckWizard: Identifiable {
    enum Mode { case createDeck, addCards }
    enum Step { case deckTitle, method, importCards, chooseDeck, cardEditor }

    /// One card in the flow. Each step gets a new page, so the page being
    /// thrown away keeps its own text while the next one starts empty.
    @Observable
    final class Page: Identifiable {
        let step: Step
        let deckTitle: String
        let savedCount: Int
        var isFlipped: Bool
        var text = ""
        var question = ""
        var answer = ""
        var error: String?

        init(step: Step, deckTitle: String = "", savedCount: Int = 0, isFlipped: Bool = false) {
            self.step = step
            self.deckTitle = deckTitle
            self.savedCount = savedCount
            self.isFlipped = isFlipped
        }

        var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

        /// The card on this page, if anything has been written.
        var draft: CardDraft? {
            let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
            let answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !question.isEmpty || !answer.isEmpty else { return nil }
            return CardDraft(question: question.isEmpty ? "Card \(savedCount + 1)" : question, answer: answer)
        }
    }

    let mode: Mode
    private(set) var page: Page
    private(set) var thrownPage: Page?
    private(set) var drafts: [CardDraft] = []

    init(mode: Mode) {
        self.mode = mode
        page = Page(step: mode == .createDeck ? .deckTitle : .chooseDeck)
    }

    var canFinish: Bool { !drafts.isEmpty || page.draft != nil }

    func flip() { page.isFlipped.toggle() }

    func clearThrownPage(_ page: Page) {
        if thrownPage === page { thrownPage = nil }
    }

    /// The Continue button. Returns `true` when the wizard is done.
    func advance(savingTo store: LibraryStore) -> Bool {
        switch page.step {
        case .deckTitle:
            guard !page.trimmedText.isEmpty else {
                page.error = "Please enter a deck title to continue."
                return false
            }
            show(Page(step: .method, deckTitle: page.trimmedText))
        case .chooseDeck:
            guard !page.trimmedText.isEmpty else {
                page.error = "Please type or pick a deck to continue."
                return false
            }
            show(Page(step: .cardEditor, deckTitle: page.trimmedText))
        case .importCards:
            let imported = CardImporter.parse(page.text)
            guard !imported.isEmpty else {
                page.error = "Please paste at least one card to continue."
                return false
            }
            drafts = imported
            commit(to: store)
            return true
        case .method, .cardEditor:
            break
        }
        return false
    }

    func chooseImport() { show(Page(step: .importCards, deckTitle: page.deckTitle, isFlipped: true)) }

    func chooseManual() { show(Page(step: .cardEditor, deckTitle: page.deckTitle)) }

    func addAnotherCard() {
        guard let draft = page.draft else { return }
        drafts.append(draft)
        show(Page(step: .cardEditor, deckTitle: page.deckTitle, savedCount: drafts.count))
    }

    func finish(savingTo store: LibraryStore) {
        if let draft = page.draft { drafts.append(draft) }
        commit(to: store)
    }

    private func show(_ next: Page) {
        thrownPage = page
        page = next
    }

    private func commit(to store: LibraryStore) {
        switch mode {
        case .createDeck: store.createDeck(titled: page.deckTitle, drafts: drafts)
        case .addCards: store.addCards(drafts, toDeckTitled: page.deckTitle)
        }
    }
}
