import Foundation
import Testing
@testable import JunethFlashcard

@MainActor
struct ParsingTests {
    @Test(arguments: [
        ("What is a page fault? :: An interrupt", "What is a page fault?", "An interrupt"),
        ("Question\tAnswer, with a comma", "Question", "Answer, with a comma"),
        ("Stack,Last in, first out", "Stack", "Last in, first out"),
        ("\"Red, green\",\"A \"\"colour\"\" pair\"", "Red, green", "A \"colour\" pair"),
        ("Only a question", "Only a question", "")
    ])
    func importsEachFormat(line: String, question: String, answer: String) {
        #expect(CardImporter.parse(line) == [CardDraft(question: question, answer: answer)])
    }

    @Test func skipsBlankLines() {
        #expect(CardImporter.parse("\n  \nA :: B\n\nC :: D\n").count == 2)
        #expect(CardImporter.parse("  \n ").isEmpty)
    }

    @Test func readsAndWritesHex() {
        #expect(RGB(hex: "#191b23")?.hex == "#191B23")
        #expect(RGB(hex: "fa0")?.hex == "#FFAA00")
        #expect(RGB(hex: "#12345") == nil)
        #expect(RGB(hex: "purple") == nil)
    }

    @Test func masteryStaysWithinTheWeek() {
        #expect(Mastery(day: 0).advanced(by: -1).day == 0)
        #expect(Mastery(day: 7).advanced(by: 2).day == 7)
        #expect(Mastery(day: 2).progress == 0.32)
    }

    @Test func wizardKeepsEachCardAndCreatesTheDeck() {
        let store = LibraryStore(fileURL: nil)
        let wizard = DeckWizard(mode: .createDeck)
        #expect(!wizard.advance(savingTo: store))
        #expect(wizard.page.error != nil)
        wizard.page.text = "Compilers"
        #expect(!wizard.advance(savingTo: store))
        wizard.chooseManual()
        #expect(!wizard.canFinish)
        wizard.page.question = "What is a lexer?"
        wizard.addAnotherCard()
        #expect(wizard.page.question.isEmpty)
        #expect(wizard.thrownPage?.question == "What is a lexer?")
        wizard.page.answer = "Only an answer"
        wizard.finish(savingTo: store)
        #expect(store.decks.last?.cards.map(\.question) == ["What is a lexer?", "Card 2"])
    }
}
