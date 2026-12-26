import Foundation
import Testing
@testable import JunethFlashcard

struct VersionPreviewTests {
    /// `[-gone-]`, `{+new+}` and `~washed~`.
    private func written(_ text: RichText) -> String {
        text.runs.map { run in
            if run.styles.contains(.removed) { return "[-\(run.text)-]" }
            if run.styles.contains(.underlined) { return "{+\(run.text)+}" }
            return run.styles.contains(.washed) ? "~\(run.text)~" : run.text
        }.joined()
    }

    private func compare(_ old: String, _ new: String) -> String { written(MarkedPage.compare(RichText(old), RichText(new))) }

    @Test func marksTheWordsThatChanged() {
        #expect(compare("A tree in an array", "A binary tree in an array") == "A {+binary +}tree in an array")
        #expect(compare("Runs in O(n)", "Runs in O(log n)") == "Runs in O({+log +}n)")
        #expect(compare("Fast and small", "Fast") == "Fast[- and small-]")
        #expect(compare("the old cat sat", "the new dog sat") == "the [-old cat-]{+new dog+} sat")
        #expect(compare("", "All new") == "{+All new+}")
        #expect(compare("Same", "Same") == "Same")
        let bold = MarkedPage.compare(RichText("a word here"), RichText(runs: [.init(text: "a "), .init(text: "word", styles: .bold), .init(text: " here")]))
        #expect(written(bold) == "a ~word~ here")
    }

    /// Without the marks, it's always the new text, and without what's new, the old one.
    @Test func losesNothing() {
        let texts = ["", "One two three", "One 2 three!", "three two One", "  spaced   out ", "é e\u{301} 👩‍👩‍👧 x", "One\ntwo", "Onetwo three three"]
        for old in texts {
            for new in texts {
                let runs = MarkedPage.compare(RichText(old), RichText(new)).runs
                #expect(runs.filter { !$0.styles.contains(.removed) }.map(\.text).joined() == new)
                #expect(runs.filter { !$0.styles.contains(.underlined) }.map(\.text).joined() == old)
            }
        }
    }

    @Test func marksEquationsWhole() {
        let x = RichText(runs: [.init(text: "So "), .equation("x^2"), .init(text: " grows")])
        let y = RichText(runs: [.init(text: "So "), .equation("x^3"), .init(text: " grows")])
        #expect(written(MarkedPage.compare(x, y)) == "So [-x^2-]{+x^3+} grows")
        #expect(written(MarkedPage.compare(RichText("So x^2 grows"), x)) == "So [-x^2-]{+x^2+} grows")

        let title = Block(.title, "Q"), old = Block(.equation, "a + b")
        var new = old
        new.text = RichText("a + c")
        let page = MarkedPage([title, new], since: [title, old])
        #expect(page.blocks.map(\.text.string) == ["Q", "a + b", "a + c"])
        #expect(page.marks[page.blocks[1].id] == .removed && page.marks[new.id] == .added)
        #expect(MarkedPage([title, old], since: [title, old]).marks.isEmpty)
    }

    @Test func marksWholeBlocks() {
        let title = Block(.title, "Heap"), body = Block(.body, "A tree"), code = Block(.code, "x = 1"), line = Block.separator(.light)
        var bullet = body
        bullet.kind = .bullet
        let new = Block(.body, "New")
        let page = MarkedPage([title, bullet, line, new], since: [title, code, body])
        #expect(page.blocks.map(\.id) == [title.id, code.id, bullet.id, line.id, new.id])
        #expect(page.blocks.map { written($0.text) } == ["Heap", "[-x = 1-]", "~A tree~", "", "{+New+}"])
        #expect(page.marks == [code.id: .removed, body.id: .restyled, line.id: .added, new.id: .added])

        // Only moved, or with nothing before it.
        #expect(MarkedPage([title, body, code], since: [title, code, body]).marks.isEmpty)
        #expect(MarkedPage([title, body], since: nil).blocks == [title, body])
        #expect(MarkedPage([title], since: [Block(.title)]).marks == [title.id: .added])
        // The title was rewritten as another block.
        let other = Block(.title, "Stack")
        #expect(MarkedPage([other], since: [title]).blocks.map { written($0.text) } == ["[-Heap-]", "{+Stack+}"])
    }

    @Test func daysStartAtFour() throws {
        func date(_ month: Int, _ day: Int, _ hour: Int, year: Int = 2026) throws -> Date {
            try #require(Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: 30)))
        }
        let today = Calendar.current.studyDay(for: try date(9, 20, 12))
        let dates = try [date(9, 20, 12), date(9, 20, 4), date(9, 20, 3), date(9, 19, 9), date(9, 18, 9), date(12, 1, 9, year: 2025)]
        let versions = dates.map {
            CardHistory.Entry(id: UUID(), date: $0, author: .you, restoredFrom: nil, text: CardText(), previous: nil, isCurrent: false)
        }
        let days = HistoryDay.days(of: versions, today: today)
        #expect(days.map(\.versions.count) == [2, 2, 1, 1])
        #expect(days.prefix(2).map(\.name) == ["Today", "Yesterday"])
        #expect(days[2].name.contains("September") && !days[2].name.contains("2026") && days[3].name.contains("2025"))
        #expect(HistoryDay.moment(dates[0], today: today) == HistoryDay.time(dates[0]))
        #expect(HistoryDay.moment(dates[3], today: today).hasPrefix("Yesterday, "))
    }

    @Test func saysWhoWroteWhat() {
        func summary(_ author: CardHistory.Author, _ text: CardText, _ previous: CardText?) -> String {
            CardHistory.Entry(id: UUID(), date: .now, author: author, restoredFrom: nil, text: text, previous: previous, isCurrent: true).summary
        }
        let card = CardText(front: [Block(.title, "Q")], back: [Block(.title, "A")])
        #expect(summary(.you, card, nil) == "You · Both sides")
        #expect(summary(.claude, card, CardText(front: card.front)) == "Claude · Answer")
        #expect(summary(.you, card, CardText(back: card.back)) == "You · Question")
    }

    /// Marks are only for show, so they can't end up in the library.
    @Test func marksAreNeverSaved() throws {
        let marked = MarkedPage([Block(.title, "New")], since: [Block(.title, "Old")]).blocks
        let saved = try JSONDecoder().decode([Block].self, from: JSONEncoder().encode(marked))
        #expect(saved.allSatisfy { $0.text.runs.allSatisfy { $0.styles == [] } })
    }
}
