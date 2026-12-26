import Foundation
import SwiftUI
import Testing
@testable import JunethFlashcard

struct PageTests {
    private func page(_ blocks: Block..., caret: Int? = nil) -> Page { Page(blocks, caret: caret) }

    /// Puts lines under a title, and the caret in the first of them.
    private func under(_ blocks: Block..., caret: Int? = nil) -> Page {
        var page = Page([Block(.title, "Q")] + blocks)
        let caret = caret ?? blocks[0].text.length
        page.select(caret..<caret, in: blocks[0].id)
        return page
    }

    private func type(_ text: String, into page: inout Page) {
        for letter in text {
            page.insert(String(letter))
            _ = page.expandShortcut()
        }
    }

    private func outline(_ page: Page) -> [String] { page.blocks.map { "\($0.kind) \($0.text.string)" } }

    // MARK: Return

    @Test(arguments: [Block.Kind.title, .subtitle, .heading, .strong, .body])
    func returnAfterALineStartsBody(kind: Block.Kind) {
        var page = kind == .title ? page(Block(kind, "One")) : under(Block(kind, "One"))
        page.pressReturn()
        #expect(outline(page).suffix(2) == ["\(kind) One", "body "])
        #expect(page.index == page.blocks.count - 1)
    }

    @Test func returnInALineSplitsItAndKeepsItsStyle() {
        var page = under(Block(.heading, "OneTwo"), caret: 3)
        page.pressReturn()
        #expect(outline(page) == ["title Q", "heading One", "heading Two"])
        #expect(page.index == 2 && page.selection == 0..<0)
    }

    @Test func returnAtTheStartMovesTheLineDown() {
        let heading = Block(.heading, "One")
        var page = under(heading, caret: 0)
        page.pressReturn()
        #expect(outline(page) == ["title Q", "body ", "heading One"])
        #expect(page.focus == heading.id)
    }

    @Test func returnGoesOnWithAListUntilABulletIsEmpty() {
        var page = under(Block(.bullet, "One"))
        page.pressTab(isBackwards: false)
        page.pressReturn()
        #expect(page.block.kind == .bullet && page.block.level == 1)
        page.pressReturn()
        #expect(outline(page) == ["title Q", "bullet One", "body "])
        #expect(page.block.level == 0)
    }

    @Test func returnOnAnEmptyLineEndsItsDecoration() {
        var page = under(Block(.body, "One", decoration: .focus))
        page.pressReturn()
        #expect(page.block.decoration == .focus)
        page.pressReturn()
        #expect(page.blocks.count == 3 && page.block.decoration == nil)
    }

    @Test func returnInCodeIsANewLineOfIt() {
        var page = under(Block(.code, "a"))
        page.pressReturn()
        #expect(outline(page) == ["title Q", "code a\n"])
        page.leaveBlock()
        #expect(outline(page) == ["title Q", "code a\n", "body "])
        #expect(page.index == 2)
    }

    // MARK: Backspace and delete

    @Test func backspaceTurnsALineIntoBodyThenJoinsItToTheOneAbove() {
        var page = page(Block(.title, "One"), Block(.heading, "Two"))
        page.select(0..<0, in: page.blocks[1].id)
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["title One", "body Two"])
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["title OneTwo"])
        #expect(page.selection == 3..<3)
    }

    @Test func backspaceRemovesAnEmptyLineAbove() {
        var page = page(Block(.title, "One"), Block(.body), Block(.body, "Two"))
        page.select(0..<0, in: page.blocks[2].id)
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["title One", "body Two"])
    }

    @Test func backspaceKeepsCodeAndTextApart() {
        var page = under(Block(.code, "a"), Block(.body, "b"))
        page.select(0..<0, in: page.blocks[2].id)
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["title Q", "code a", "body b"])
        #expect(page.index == 1 && page.selection == 1..<1)
    }

    @Test func backspaceRemovesEmptyCode() {
        var page = under(Block(.code))
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["title Q", "body "])
    }

    @Test func deleteAtTheEndJoinsTheLineBelow() {
        var page = page(Block(.title, "One"), Block(.body, "Two"))
        page.pressDeleteAtEnd()
        #expect(outline(page) == ["title OneTwo"])
        #expect(page.selection == 3..<3)
    }

    // MARK: Tab

    @Test func tabIndentsBulletsUpToThreeLevels() {
        var page = under(Block(.bullet, "One"))
        for _ in 0..<5 { page.pressTab(isBackwards: false) }
        #expect(page.block.level == 2)
        for _ in 0..<5 { page.pressTab(isBackwards: true) }
        #expect(page.block.level == 0)
    }

    @Test func tabInCodeIsFourSpaces() {
        var page = under(Block(.code))
        page.pressTab(isBackwards: false)
        #expect(page.block.text.string == "    ")
    }

    // MARK: Commands

    @Test func codeTakesOverAnEmptyLineAndGoesBelowAnother() {
        var empty = under(Block(.body))
        empty.setKind(.code)
        #expect(outline(empty) == ["title Q", "code "])
        var written = under(Block(.body, "One"))
        written.setKind(.code)
        #expect(outline(written) == ["title Q", "body One", "code "])
        #expect(written.index == 2)
    }

    @Test func choosingADecorationAgainTakesItOff() {
        var page = page(Block(.title, "One"))
        page.toggle(.focus)
        page.toggle(.block)
        #expect(page.block.decoration == .block && page.block.kind == .title)
        page.toggle(.block)
        #expect(page.block.decoration == nil)
    }

    @Test func boldAppliesToTheSelectionOrToWhatIsTypedNext() {
        var page = page(Block(.body, "one two"))
        page.select(4..<7, in: page.focus)
        page.toggle(.bold)
        #expect(page.block.text.runs == [.init(text: "one "), .init(text: "two", styles: .bold)])
        page.toggle(.bold)
        #expect(page.block.text.runs == [.init(text: "one two")])

        page.select(7..<7, in: page.focus)
        page.toggle(.bold)
        page.insert("!")
        page.insert("!")
        #expect(page.block.text.runs == [.init(text: "one two"), .init(text: "!!", styles: .bold)])
    }

    // MARK: Typed shortcuts

    @Test(arguments: [("## ", Block.Kind.subtitle), ("### ", .heading), ("#### ", .strong), ("- ", .bullet), ("```", .code)])
    func lineShortcuts(typed: String, kind: Block.Kind) {
        var page = under(Block(.body))
        type(typed, into: &page)
        #expect(outline(page) == ["title Q", "\(kind) "])
        #expect(page.selection == 0..<0)
    }

    @Test func quoteMarkIsFocus() {
        var page = page(Block(.body))
        type("> a", into: &page)
        #expect(page.block.decoration == .focus && page.block.text.string == "a")
    }

    @Test func marksAroundWordsStyleThem() {
        var page = page(Block(.body))
        type("a **b c** *d* `e` f", into: &page)
        #expect(page.block.text.runs == [
            .init(text: "a "), .init(text: "b c", styles: .bold), .init(text: " "),
            .init(text: "d", styles: .italic), .init(text: " "), .init(text: "e", styles: .code), .init(text: " f")
        ])
    }

    @Test(arguments: ["2*3*4", "2 * 3 * 4", "a ** b", "``", "**", "* a*"])
    func otherMarksStayAsTyped(text: String) {
        var page = page(Block(.body))
        type(text, into: &page)
        #expect(page.block.text == RichText(text))
    }

    @Test func aBacktickOrMovingOnLeavesInlineCode() {
        for usesBacktick in [true, false] {
            var page = page(Block(.body))
            page.toggle(.code)
            page.insert("x")
            if usesBacktick { type("`", into: &page) } else { page.leaveInlineCode() }
            page.insert("y")
            #expect(page.block.text.runs == [.init(text: "x", styles: .code), .init(text: "y")])
        }
    }

    @Test func pastedLinesBecomeBlocks() {
        var page = page(Block(.title, "One"))
        page.insert(" more\nTwo\nThree")
        #expect(outline(page) == ["title One more", "body Two", "body Three"])
        var code = under(Block(.code))
        code.insert("a\nb")
        #expect(outline(code) == ["title Q", "code a\nb"])
    }

    // MARK: New lines

    @Test func aLineOpensAnywhereOnThePage() {
        for index in 0...2 {
            var page = page(Block(.title, "One"), Block(.code, "Two"))
            page.openLine(at: index)
            #expect(page.blocks.count == 3 && page.index == max(1, index) && page.block.kind == .body && page.block.text.isEmpty)
        }
    }

    @Test func aBlankLineIsUsedInsteadOfAnother() {
        var page = page(Block(.title, "One"), Block(.body), Block(.body, "Two"))
        for index in 1...2 {
            page.select(0..<0, in: page.blocks[0].id)
            page.openLine(at: index)
            #expect(page.blocks.count == 3 && page.index == 1)
        }
    }

    @Test func removingABlankLineMovesTheCaretToItsNeighbour() {
        var page = page(Block(.title, "One"), Block(.body, "Two"))
        page.openLine(at: 1)
        page.removeBlank(page.focus)
        #expect(outline(page) == ["title One", "body Two"] && page.index == 0 && page.selection == 3..<3)
        page.removeBlank(page.focus)
        #expect(page.blocks.count == 2)
        // An empty title stays.
        var only = Page([Block(.title)])
        only.removeBlank(only.focus)
        #expect(only.blocks.count == 1)
    }

    @Test func aLineOpenedInAListOrBoxIsPartOfIt() {
        var bullet = Block(.bullet, "Two", decoration: .block)
        bullet.level = 1
        var page = under(Block(.bullet, "One", decoration: .block), bullet, Block(.body, "Three"))
        page.openLine(at: 3)
        #expect(page.block.kind == .body && page.block.decoration == nil)
        page.openLine(at: 2)
        #expect(page.block.kind == .bullet && page.block.level == 1 && page.block.decoration == .block)
    }

    @Test func movingABlockKeepsTheCaretInItsLine() {
        let one = Block(.heading, "One"), two = Block(.body, "Two"), three = Block(.bullet, "Three")
        var page = under(one, two, three)
        page.move(one.id, to: 3)
        #expect(outline(page) == ["title Q", "body Two", "bullet Three", "heading One"] && page.focus == one.id)
        page.move(three.id, to: 1)
        #expect(outline(page) == ["title Q", "bullet Three", "body Two", "heading One"] && page.focus == one.id)
        page.move(two.id, to: 9)
        #expect(outline(page) == ["title Q", "bullet Three", "heading One", "body Two"])
    }

    // MARK: Title

    @Test func aBlockPutOnTheTitleTakesItsPlace() {
        var bullet = Block(.bullet, "Two", decoration: .focus)
        bullet.level = 2
        var page = page(Block(.title, "One", decoration: .block), Block(.body, "Three"), bullet)
        let title = page.focus
        page.move(bullet.id, to: 0)
        #expect(outline(page) == ["title Two", "body One", "body Three"])
        #expect(page.blocks[0].decoration == .focus && page.blocks[0].level == 0 && page.blocks[1].decoration == .block)
        #expect(page.focus == title && page.index == 1)
    }

    @Test func codeAndSeparatorsStopUnderTheTitle() {
        for block in [Block(.code, "x"), .separator(.light)] {
            var page = page(Block(.title, "One"), Block(.body, "Two"), block)
            page.move(block.id, to: 0)
            #expect(page.blocks.map(\.kind) == [.title, block.kind, .body])
        }
    }

    @Test func theTitleDoesNotMove() {
        var page = page(Block(.title, "One"), Block(.body, "Two"))
        page.move(page.blocks[0].id, to: 1)
        #expect(outline(page) == ["title One", "body Two"])
    }

    @Test func aBlockPutOnAnEmptyTitleLeavesNothingBehind() {
        var page = page(Block(.title), Block(.code, "x"), Block(.body, "Two"))
        page.move(page.blocks[2].id, to: 0)
        #expect(outline(page) == ["title Two", "code x"] && page.index == 0)
    }

    @Test func returnAtTheStartOfTheTitleEmptiesIt() {
        let title = Block(.title, "One")
        var page = page(title, Block(.body, "Two"), caret: 0)
        page.pressReturn()
        #expect(outline(page) == ["title ", "body One", "body Two"])
        #expect(page.focus == title.id && page.selection == 0..<0)
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["title One", "body Two"] && page.focus == title.id)
    }

    @Test func returnInTheTitleLeavesTheRestAsBody() {
        var page = page(Block(.title, "OneTwo"), caret: 3)
        page.pressReturn()
        #expect(outline(page) == ["title One", "body Two"] && page.index == 1)
    }

    @Test func deletingAnEmptyTitleBringsUpTheLineBelow() {
        for usesBackspace in [true, false] {
            var text = page(Block(.title), Block(.bullet, "Two"), Block(.body, "Three"))
            if usesBackspace { text.pressBackspaceAtStart() } else { text.pressDeleteAtEnd() }
            #expect(outline(text) == ["title Two", "body Three"] && text.index == 0 && text.selection == 0..<0)
            // Code can't be the title.
            var code = page(Block(.title), Block(.code, "x"))
            if usesBackspace { code.pressBackspaceAtStart() } else { code.pressDeleteAtEnd() }
            #expect(outline(code) == ["title ", "code x"] && code.index == 0)
        }
    }

    @Test func backspaceAtTheStartOfTheTitleOnlyTakesOffItsBox() {
        var page = page(Block(.title, "One", decoration: .block), Block(.body, "Two"), caret: 0)
        for _ in 0..<2 {
            page.pressBackspaceAtStart()
            #expect(outline(page) == ["title One", "body Two"] && page.block.decoration == nil)
        }
    }

    @Test(arguments: ["# ", "## ", "### ", "#### ", "- "])
    func theTitleKeepsItsStyle(typed: String) {
        var page = page(Block(.title))
        type(typed, into: &page)
        #expect(outline(page) == [typed == "# " ? "title " : "title \(typed)"])
        for kind in [Block.Kind.subtitle, .heading, .strong, .body, .bullet] { page.setKind(kind) }
        #expect(page.block.kind == .title)
    }

    @Test func noOtherLineCanBeATitle() {
        var page = under(Block(.body))
        type("# a", into: &page)
        page.setKind(.title)
        #expect(outline(page) == ["title Q", "body # a"])
    }

    @Test func codeAndSeparatorsGoUnderAnEmptyTitle() {
        var code = page(Block(.title))
        type("```", into: &code)
        #expect(outline(code) == ["title ", "code "] && code.index == 1)
        var line = page(Block(.title, "One"), caret: 0)
        line.insertSeparator(.regular)
        #expect(outline(line) == ["title One", "separator "] && line.index == 1)
    }

    @Test func everySideGetsOneTitle() {
        func kinds(_ blocks: Block...) -> [Block.Kind] {
            var card = Card(dueOn: .now)
            card[.back] = blocks
            return card.back.map(\.kind)
        }
        #expect(kinds() == [.title])
        #expect(kinds(Block(.subtitle, "One"), Block(.title, "Two")) == [.title, .subtitle])
        #expect(kinds(Block(.body), Block(.bullet, "One"), Block(.body)) == [.title])
        #expect(kinds(Block(.code, "x")) == [.title, .code])
        #expect(kinds(.separator(.light), Block(.body, "One")) == [.title, .separator, .body])
        // Left empty on purpose.
        #expect(kinds(Block(.title), Block(.body, "One")) == [.title, .body])
    }

    // MARK: Separators

    @Test func aSeparatorTakesOverAnEmptyLineAndIsSelected() {
        var page = page(Block(.title, "One"))
        page.pressReturn()
        page.insertSeparator(.heavy)
        #expect(outline(page) == ["title One", "separator "])
        #expect(page.blocks[1].weight == .heavy && page.index == 1 && page.selection == 0..<0)
        page.pressReturn()
        #expect(outline(page) == ["title One", "separator ", "body "] && page.index == 2)
        // Backspace takes back the line, then the separator.
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["title One", "separator "] && page.index == 1)
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["title One"] && page.selection == 3..<3)
    }

    @Test func writingOnASeparatorGoesUnderIt() {
        var page = under(Block(.body))
        page.insertSeparator(.light)
        page.toggle(.bold)
        page.insert("One\nTwo")
        #expect(outline(page) == ["title Q", "separator ", "body One", "body Two"])
        #expect(page.blocks.allSatisfy { $0.text.runs.allSatisfy { $0.styles.isEmpty } })
    }

    @Test func deleteOnASeparatorGoesToTheLineBelow() {
        let line = Block.separator(.regular)
        var page = page(Block(.title, "One"), line, Block(.body, "Two"))
        page.select(0..<0, in: line.id)
        page.pressDeleteAtEnd()
        #expect(outline(page) == ["title One", "body Two"] && page.index == 1 && page.selection == 0..<0)
        var last = self.page(Block(.title, "One"), line)
        last.select(0..<0, in: line.id)
        last.pressDeleteAtEnd()
        #expect(outline(last) == ["title One"] && last.selection == 3..<3)
    }

    @Test func backspaceUnderASeparatorKeepsTheTextThere() {
        let two = Block(.body, "Two")
        var page = page(Block(.title, "One"), .separator(.regular), two)
        page.select(0..<0, in: two.id)
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["title One", "body Two"] && page.index == 1)
    }

    @Test func aSeparatorGoesBelowALineOrAboveItFromItsStart() {
        var below = under(Block(.body, "One"), Block(.body, "Two"))
        below.insertSeparator(.light)
        #expect(outline(below) == ["title Q", "body One", "separator ", "body Two"] && below.index == 2)
        var above = under(Block(.body, "One"), caret: 0)
        above.insertSeparator(.light)
        #expect(outline(above) == ["title Q", "separator ", "body One"] && above.index == 1)
    }

    @Test func deleteTakesAwayASeparatorBelow() {
        var page = page(Block(.body, "One"), .separator(.regular), Block(.body, "Two"))
        page.pressDeleteAtEnd()
        #expect(outline(page) == ["title One", "body Two"])
    }

    @Test(arguments: ["---", "—-"])
    func dashesMakeASeparator(typed: String) {
        var page = under(Block(.body))
        type(typed, into: &page)
        #expect(outline(page) == ["title Q", "separator "] && page.index == 1)
    }

    // MARK: Menu

    @Test func menuFindsNamesFirstThenOtherWords() {
        func matching(_ query: String) -> [EditorCommand] { EditorCommand.matching(query, inTitle: false) }
        #expect(matching("") == EditorCommand.allCases.filter { $0 != .title })
        #expect(matching("b") == [.body, .bullet, .block, .bold, .focus])
        #expect(matching("code") == [.code, .inlineCode])
        #expect(matching("H2") == [.subtitle])
        #expect(matching("list") == [.bullet])
        #expect(matching("quote") == [.focus])
        #expect(matching("sep") == [.separator, .extraLightSeparator, .lightSeparator, .heavySeparator])
        #expect(matching("zzz").isEmpty)
        #expect(matching("title").isEmpty)
    }

    @Test func menuOffersTheTitleNoOtherStyle() {
        #expect(EditorCommand.matching("b", inTitle: true) == [.block, .bold, .focus])
        #expect(EditorCommand.matching("code", inTitle: true) == [.code, .inlineCode])
        #expect(EditorCommand.matching("sub", inTitle: true).isEmpty)
    }

    @Test func bodyEndsBoldAndItalic() {
        for kind in [Block.Kind.body, .heading, .title] {
            var page = kind == .title ? page(Block(.title)) : under(Block(kind))
            page.toggle(.italic)
            page.toggle(.bold)
            type("One ", into: &page)
            EditorCommand.body.apply(to: &page)
            type("two", into: &page)
            #expect(page.block.text.runs == [.init(text: "One ", styles: [.bold, .italic]), .init(text: "two")])
            #expect(page.block.kind == (kind == .title ? .title : .body))
        }
        #expect(EditorCommand.matching("body", inTitle: true).isEmpty)
        #expect(EditorCommand.matching("body", inTitle: true, isStyled: true) == [.body])
        #expect(EditorCommand.matching("italics", inTitle: false) == [.italic])
    }

    @Test func menuFindsEquationsByManyNames() {
        for word in ["eq", "math", "latex", "formula"] {
            #expect(EditorCommand.matching(word, inTitle: false) == [.equation, .inlineEquation])
        }
        #expect(EditorCommand.matching("inline", inTitle: true) == [.inlineCode, .inlineEquation])
    }

    // MARK: Equations

    @Test func dollarsMakeAnEquationInTheLine() {
        var page = under(Block(.body))
        type("Now $x^2$, $y$$ and", into: &page)
        #expect(page.block.text.runs == [
            .init(text: "Now "), .equation("x^2"), .init(text: ", "), .equation("y"), .init(text: "$ and")
        ])
        #expect(page.block.text.length == 13 && page.selection == 13..<13)
        #expect(page.block.text.marked == "Now \u{FFFC}, \u{FFFC}$ and" && page.block.text.copied == "Now $x^2$, $y$$ and")
    }

    @Test(arguments: ["$5 and $6", "a$b$", "$ x$", "$x $", "\\$x$", "$x\\$"])
    func dollarsCanBeOnlyDollars(typed: String) {
        var page = under(Block(.body))
        type(typed, into: &page)
        #expect(!page.block.text.hasEquation && page.block.text.string == typed)
    }

    @Test func writingAfterAnEquationHasTheStylesFromBeforeIt() {
        var page = under(Block(.body))
        type("**a** ", into: &page)
        page.toggle(.bold)
        type("b $x$c", into: &page)
        #expect(page.block.text.runs == [
            .init(text: "a", styles: .bold), .init(text: " "), .init(text: "b ", styles: .bold), .equation("x"), .init(text: "c", styles: .bold)
        ])
        // Styles leave the equation alone.
        page.select(3..<6, in: page.focus)
        page.toggle(.code)
        #expect(page.block.text[3..<6].runs.map(\.styles) == [[.bold, .code], .equation, [.bold, .code]])
        page.toggle(.code)
        #expect(page.block.text[3..<6].runs.map(\.styles) == [.bold, .equation, .bold])
    }

    @Test func anEquationIsOnePlace() {
        let text = RichText(runs: [.init(text: "a"), .equation("\\frac12"), .equation("y"), .init(text: "b")])
        #expect(text.length == 4 && text.runs.count == 4)
        #expect(text[1..<2].runs == [.equation("\\frac12")] && text.equation(at: 2) == "y")
        #expect(text.equation(at: 0) == nil && text.equation(at: 4) == nil && text.equation(at: -1) == nil)
        var page = under(Block(.body, text), caret: 3)
        page.delete(2..<3)
        #expect(page.block.text.string == "a\\frac12b")
        page.setEquation(at: 1, in: page.focus, to: nil)
        #expect(page.block.text.runs == [.init(text: "ab")] && page.selection == 1..<1)
    }

    @Test func equationsAreSavedByName() throws {
        let block = Block(.body, RichText(runs: [.init(text: "a "), .equation("x"), .equation("")]))
        let data = try JSONEncoder().encode(block)
        #expect(String(decoding: data, as: UTF8.self).contains(#""styles":["equation"]"#))
        #expect(try JSONDecoder().decode(Block.self, from: data) == block)
    }

    @Test func pastedDollarsMakeEquationsButNotOfPrices() {
        func read(_ text: String) -> [RichText.Run] { RichText(readingEquationsIn: text).runs }
        #expect(read("$a$ and $b+c$.") == [.equation("a"), .init(text: " and "), .equation("b+c"), .init(text: ".")])
        for text in ["From $5-$6", "$5 or $6", "$$x$$", "US$5$", "no signs", "$", "$$", ""] { #expect(read(text) == RichText(text).runs, "\(text)") }
        var page = under(Block(.body))
        page.insert("One $x$\n$y$ 👩‍👩‍👧 two", readsEquations: true)
        #expect(page.blocks.map(\.text.copied) == ["Q", "One $x$", "$y$ 👩‍👩‍👧 two"])
        #expect(page.selection.lowerBound == page.block.text.length)
        var block = under(Block(.equation))
        block.insert("$$\n\\frac{a}{b}\n$$ ", readsEquations: true)
        #expect(outline(block) == ["title Q", "equation \\frac{a}{b}"])
    }

    @Test func anEquationBlockKeepsWhatIsTyped() {
        var page = under(Block(.body))
        type("$$", into: &page)
        #expect(outline(page) == ["title Q", "equation "])
        type("**a** `b` $c$ - ", into: &page)
        #expect(outline(page) == ["title Q", "equation **a** `b` $c$ - "] && page.block.text.runs.count == 1)
        page.toggle(.bold)
        page.toggle(.focus)
        #expect(page.block.text.runs[0].styles == [] && page.block.decoration == nil)
        page.pressReturn()
        #expect(outline(page).last == "body " && page.blocks.count == 3 && page.index == 2)
        page.pressBackspaceAtStart()
        #expect(page.index == 1 && page.blocks.count == 2)
    }

    @Test func anEmptyEquationBlockTurnsBackIntoALine() {
        for usesReturn in [true, false] {
            var page = under(Block(.equation))
            if usesReturn { page.pressReturn() } else { page.pressBackspaceAtStart() }
            #expect(outline(page) == ["title Q", "body "])
        }
        var written = under(Block(.body, "One"))
        written.setKind(.equation)
        #expect(outline(written) == ["title Q", "body One", "equation "])
        var title = page(Block(.title))
        type("$$", into: &title)
        #expect(outline(title) == ["title ", "equation "] && title.index == 1)
        #expect([Block(.equation, "x")].titled.map(\.kind) == [.title, .equation])
    }

    // MARK: Selected blocks

    /// A title and lines called A to D, with some of them selected.
    private func selecting(_ anchor: Int, _ head: Int, _ blocks: [Block]? = nil) -> Page {
        let blocks = blocks ?? [Block(.title, "Q")] + ["A", "B", "C", "D"].map { Block(.body, $0) }
        var page = Page(blocks)
        page.select(0..<0, in: blocks[anchor].id)
        page.selectBlocks(from: blocks[anchor].id, to: blocks[head].id)
        return page
    }

    @Test func aSelectionGrowsAndShrinksFromWhereItStarted() {
        var page = selecting(2, 2)
        page.extendBlocks(by: 1)
        #expect(page.selectedBlocks == 2..<4)
        page.extendBlocks(by: -2)
        #expect(page.selectedBlocks == 1..<3)
        page.extendBlocks(by: -9)
        #expect(page.selectedBlocks == 0..<3)
        page.extendBlocks(by: 9)
        #expect(page.selectedBlocks == 2..<5)
        page.selectAllBlocks()
        #expect(page.selectedBlocks == 0..<5)
        page.select(0..<1, in: page.blocks[1].id)
        #expect(page.selectedBlocks == nil)
    }

    @Test(arguments: [(3, 1), (1, 3)]) func deletingBlocksLeavesTheCaretAbove(anchor: Int, head: Int) {
        var page = selecting(anchor, head)
        page.deleteBlocks()
        #expect(outline(page) == ["title Q", "body D"] && page.index == 0 && page.selection == 1..<1 && page.selectedBlocks == nil)
    }

    @Test func deletingTheTitleTooEmptiesIt() {
        var page = selecting(0, 2)
        page.deleteBlocks()
        #expect(outline(page) == ["title ", "body C", "body D"] && page.index == 0)
        page.selectAllBlocks()
        page.deleteBlocks()
        #expect(outline(page) == ["title "])
    }

    @Test func whatIsTypedTakesTheirPlace() {
        var page = selecting(1, 3)
        page.insert("x")
        #expect(outline(page) == ["title Q", "body x", "body D"] && page.index == 1 && page.selection == 1..<1)
        page = selecting(0, 4)
        page.insert("x\ny")
        #expect(outline(page) == ["title x", "body y"])
        page = selecting(2, 3)
        page.insertSeparator(.light)
        #expect(outline(page) == ["title Q", "body A", "separator ", "body D"] && page.index == 2)
    }

    @Test func copiedBlocksGoInWhole() {
        let copied = [Block(.title, "T"), Block(.code, "x\ny"), Block.separator(.heavy)]
        func paste(_ page: Page) -> Page {
            var page = page
            page.insert(copied)
            #expect(Set(page.blocks.map(\.id)).count == page.blocks.count && !copied.contains { page.blocks.map(\.id).contains($0.id) })
            return page
        }
        #expect(outline(paste(page(Block(.title)))) == ["title T", "code x\ny", "separator "])
        #expect(outline(paste(page(Block(.title, "Q"), Block(.body, "A")))) == ["title Q", "subtitle T", "code x\ny", "separator ", "body A"])
        #expect(outline(paste(under(Block(.body), Block(.body, "B")))) == ["title Q", "subtitle T", "code x\ny", "separator ", "body B"])
        #expect(outline(paste(under(Block(.body, "A"), caret: 0))) == ["title Q", "subtitle T", "code x\ny", "separator ", "body A"])
        #expect(outline(paste(under(Block(.body, "A"), caret: 1))) == ["title Q", "body A", "subtitle T", "code x\ny", "separator "])
        let replaced = paste(selecting(1, 4))
        #expect(outline(replaced) == ["title Q", "subtitle T", "code x\ny", "separator "] && replaced.index == 3)
        #expect(outline(paste(selecting(0, 4))) == ["title T", "code x\ny", "separator "])
    }

    @Test func selectedBlocksAreStyledTogether() {
        let code = Block(.code, "c"), bold = Block(.body, RichText("b", .bold))
        var page = selecting(0, 4, [Block(.title, "Q"), Block(.body, "a"), bold, code, .separator(.light)])
        for command in [EditorCommand.bullet, .focus, .bold] { command.apply(to: &page) }
        #expect(outline(page) == ["title Q", "bullet a", "bullet b", "code c", "separator "])
        #expect(page.blocks.map(\.decoration) == [.focus, .focus, .focus, nil, nil])
        #expect(page.blocks.map { $0.text.isAll(.bold) } == [true, true, true, false, true])
        page.pressTab(isBackwards: false)
        #expect(page.blocks.map(\.level) == [0, 1, 1, 0, 0] && page.selectedBlocks == 0..<5)
        for command in [EditorCommand.body, .focus, .bold] { command.apply(to: &page) }
        #expect(page.blocks.map(\.decoration) == [nil, nil, nil, nil, nil] && page.blocks[1].level == 0)
        #expect(page.blocks[2].text.runs == [.init(text: "b")])
    }

    @Test func selectedBlocksMoveTogether() {
        var page = selecting(1, 2)
        let ids = page.blocks[1..<3].map(\.id)
        page.move(ids, to: 3)
        #expect(outline(page) == ["title Q", "body C", "body D", "body A", "body B"] && page.selectedBlocks == 3..<5)
        page.move(ids, to: 0)
        #expect(outline(page) == ["title Q", "body A", "body B", "body C", "body D"])
    }

    @Test func blocksAreCopiedAsPlainTextToo() {
        var bullet = Block(.bullet, RichText(runs: [.init(text: "a "), .equation("x^2")]))
        bullet.level = 1
        #expect([Block(.title, "Q"), bullet, .separator(.light), Block(.equation, "y"), Block(.code, "1\n2")].copied == "Q\n\t- a $x^2$\n---\n$$y$$\n1\n2")
    }

    // MARK: Spacing

    @Test func headingsKeepToTheirOwnSpace() {
        let places = PageMetrics([Block(.title), Block(.body), Block(.body), Block(.heading), Block(.bullet), Block(.bullet)]).places
        #expect(places.map(\.above) == [0, 23, 16, 32, 14, 8])
    }

    @Test func separatorsKeepToTheirOwnSpace() {
        let places = PageMetrics([Block(.title), .separator(.light), Block(.title), Block(.body)]).places
        #expect(places.map(\.above) == [0, 24, 24, 23])
    }

    @Test func neighboursWithTheSameDecorationShareIt() {
        let blocks = [Block(.body, "a", decoration: .block), Block(.body, "b", decoration: .block), Block(.body, "c"), Block(.body, "d", decoration: .focus)]
        let metrics = PageMetrics(blocks)
        #expect(metrics.groups == [
            .init(id: .init(decoration: .block, first: blocks[0].id), blocks: 0..<2),
            .init(id: .init(decoration: .focus, first: blocks[3].id), blocks: 3..<4)
        ])
        #expect(metrics.places.map(\.above) == [12, 16, 28, 16])
        #expect(metrics.places.map(\.leading) == [14, 14, 0, 16])
    }
}

@MainActor
struct PageEditorTests {
    private func type(_ text: String, into editor: PageEditor) { text.forEach { editor.insert(String($0)) } }

    @Test func undoAndRedoStepThroughChanges() {
        let editor = PageEditor(Card(dueOn: .now), side: .front)
        let empty = editor.page.blocks
        editor.insert("One")
        let written = editor.page.blocks
        editor.toggle(.bold)
        editor.leaveBlock()
        #expect(editor.page.blocks.count == 2)
        editor.undoManager.undo()
        #expect(editor.page.blocks == written)
        editor.undoManager.undo()
        #expect(editor.page.blocks == empty)
        #expect(!editor.undoManager.canUndo)
        editor.undoManager.redo()
        editor.undoManager.redo()
        #expect(editor.page.blocks.count == 2)
        #expect(!editor.undoManager.canRedo)
    }
}

@MainActor
struct TypesetTests {
    private nonisolated static let texts = [
        "", "O(1) constant time", "one\ntwo\n",
        "What is the average-case time complexity of searching for a key in a well-distributed hash table?",
        "When is P → Q false?", "Client  ── SYN ──▶  Server", "Smile 😀 in a line"
    ]

    init() { FontLibrary.registerBundledFonts() }

    /// A letter from another font mustn't push its line taller.
    @Test(arguments: texts, Typeface.allCases)
    func everyLineIsTheHeightItIsGiven(text: String, face: Typeface) {
        for kind in Block.Kind.allCases {
            let look = TextLook(style: PageStyle.style(kind, face), ink: .white, pill: .white, wash: .white, faded: .white)
            let mixed = RichText(text) + RichText(text.isEmpty ? "" : "code", .code)
            for text in [RichText(text), mixed] {
                let typeset = Typeset.text(text, look, width: 504)
                let view = BlockTextView(id: UUID(), editor: PageEditor(Card(dueOn: .now), side: .front), kind: .body)
                view.show(text, look)
                #expect(view.written == text)
                view.frame = CGRect(x: 0, y: 0, width: 504, height: typeset.size.height)
                let manager = view.textLayoutManager!
                manager.ensureLayout(for: manager.documentRange)
                let used = manager.usageBoundsForTextContainer.height
                // An empty last line may be left out of the view's own count.
                let short = typeset.size.height - used
                #expect(short == 0 || (short == look.style.lineHeight && (text.isEmpty || text.string.hasSuffix("\n"))), "\(kind) \(short)")
            }
        }
    }
    /// The view and the finished card agree on the height, and a tall equation gets the room it needs.
    @Test(arguments: Typeface.allCases)
    func equationsFitInTheirLines(face: Typeface) {
        let tall = "\\sum_{i=0}^{n} \\frac{\\frac{a}{b}}{c}", flat = "x + y"
        for kind in [Block.Kind.title, .body, .bullet] {
            let look = TextLook(style: PageStyle.style(kind, face), ink: .white, pill: .white, wash: .white, faded: .white)
            func height(_ text: RichText, width: CGFloat = 504) -> CGFloat {
                let typeset = Typeset.text(text, look, width: width)
                let view = BlockTextView(id: UUID(), editor: PageEditor(Card(dueOn: .now), side: .front), kind: .body)
                view.show(text, look)
                #expect(view.written == text)
                view.frame = CGRect(x: 0, y: 0, width: width, height: typeset.size.height)
                let manager = view.textLayoutManager!
                manager.ensureLayout(for: manager.documentRange)
                #expect(abs(typeset.size.height - manager.usageBoundsForTextContainer.height) < 1.01)
                #expect(typeset.size.width <= width)
                return typeset.size.height
            }
            let line = look.style.lineHeight
            #expect(height(RichText(runs: [.init(text: "So "), .equation(flat), .init(text: " it is")])) == line)
            #expect(height(RichText(runs: [.equation("")])) == line)
            let one = height(RichText(runs: [.init(text: "So "), .equation(tall), .init(text: " it is")]))
            #expect(one >= InlineEquation(tall, look, ink: .white).art.height && one > line)
            // Only its own line grows.
            #expect(abs(height(RichText(runs: [.equation(tall), .init(text: "\nTwo\nThree")])) - one - 2 * line) < 1.01)
            _ = height(RichText(runs: [.init(text: "So "), .equation(tall + tall + tall + tall + tall)]), width: 120)
        }
    }

    /// Everything the menu's names and the spec promise, and what the learner is likely to try first.
    @Test(arguments: [
        "x^2", "\\frac{-b \\pm \\sqrt{b^2-4ac}}{2a}", "\\sum_{i=0}^{n} i^2", "\\int_0^\\infty e^{-x^2}\\,dx", "\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}",
        "\\begin{cases} x & x > 0 \\\\ -x & \\text{otherwise} \\end{cases}", "\\begin{aligned} a &= b \\\\ &= c \\end{aligned}", "\\lim_{h \\to 0} f(h)",
        "O(n \\log n)", "\\mathbb{R}", "\\vec{F}", "\\binom{n}{k}", "\\left( \\frac{1}{2} \\right)^n", "p \\land q \\implies r", "a \\\\ b", "é 日本 😀"
    ])
    func commonLatexIsDrawn(latex: String) throws {
        #expect(Latex.problem(in: latex) == nil)
        for isInline in [true, false] {
            let art = try #require(EquationArt.drawn(latex, size: 20, ink: .white, isInline: isInline))
            #expect(art.width > 4 && art.height > 4)
        }
    }

    @Test func unfinishedLatexSaysWhatIsWrong() {
        for latex in ["\\frac{a}{", "\\fra", "{", "\\begin{pmatrix} a"] {
            #expect(Latex.problem(in: latex)?.isEmpty == false && EquationArt.block(latex, ink: .white) == nil, "\(latex)")
        }
        #expect(Latex.problem(in: "") == nil && EquationArt.block(" ", ink: .white) == nil)
    }

    /// As on the home screen, where the title shares its card's height with other things.
    @MainActor @Test func aTitleWithAnEquationUsesItsSecondLine() {
        var card = Card(dueOn: .now)
        card[.front] = [Block(.title, RichText(runs: [.init(text: "Why does push on a binary heap take "), .equation("O(\\log n)"), .init(text: "?")]))]
        func height(_ room: CGFloat) -> CGFloat {
            let title = CardTitle(card: card, style: .display, width: 440, lines: 2).lineLimit(2)
            return NSHostingController(rootView: title).sizeThatFits(in: CGSize(width: 440, height: room)).height
        }
        #expect(height(49) == height(1000) && height(49) > 1.5 * TextStyle.display.lineHeight * 0.6)
    }
}
