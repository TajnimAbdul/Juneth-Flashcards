import Foundation
import Testing
@testable import JunethFlashcard

struct PageTests {
    private func page(_ blocks: Block..., caret: Int? = nil) -> Page { Page(blocks, caret: caret) }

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
        var page = page(Block(kind, "One"))
        page.pressReturn()
        #expect(outline(page) == ["\(kind) One", "body "])
        #expect(page.index == 1)
    }

    @Test func returnInALineSplitsItAndKeepsItsStyle() {
        var page = page(Block(.title, "OneTwo"), caret: 3)
        page.pressReturn()
        #expect(outline(page) == ["title One", "title Two"])
        #expect(page.index == 1 && page.selection == 0..<0)
    }

    @Test func returnAtTheStartMovesTheLineDown() {
        let title = Block(.title, "One")
        var page = page(title, caret: 0)
        page.pressReturn()
        #expect(outline(page) == ["body ", "title One"])
        #expect(page.focus == title.id)
    }

    @Test func returnGoesOnWithAListUntilABulletIsEmpty() {
        var page = page(Block(.bullet, "One"))
        page.pressTab(isBackwards: false)
        page.pressReturn()
        #expect(page.block.kind == .bullet && page.block.level == 1)
        page.pressReturn()
        #expect(outline(page) == ["bullet One", "body "])
        #expect(page.block.level == 0)
    }

    @Test func returnOnAnEmptyLineEndsItsDecoration() {
        var page = page(Block(.body, "One", decoration: .focus))
        page.pressReturn()
        #expect(page.block.decoration == .focus)
        page.pressReturn()
        #expect(page.blocks.count == 2 && page.block.decoration == nil)
    }

    @Test func returnInCodeIsANewLineOfIt() {
        var page = page(Block(.code, "a"))
        page.pressReturn()
        #expect(outline(page) == ["code a\n"])
        page.leaveBlock()
        #expect(outline(page) == ["code a\n", "body "])
        #expect(page.index == 1)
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
        var page = page(Block(.title), Block(.body, "Two"))
        page.select(0..<0, in: page.blocks[1].id)
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["body Two"])
    }

    @Test func backspaceKeepsCodeAndTextApart() {
        var page = page(Block(.code, "a"), Block(.body, "b"))
        page.select(0..<0, in: page.blocks[1].id)
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["code a", "body b"])
        #expect(page.index == 0 && page.selection == 1..<1)
    }

    @Test func backspaceRemovesEmptyCode() {
        var page = page(Block(.code))
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["body "])
    }

    @Test func deleteAtTheEndJoinsTheLineBelow() {
        var page = page(Block(.title, "One"), Block(.body, "Two"))
        page.pressDeleteAtEnd()
        #expect(outline(page) == ["title OneTwo"])
        #expect(page.selection == 3..<3)
    }

    // MARK: Tab

    @Test func tabIndentsBulletsUpToThreeLevels() {
        var page = page(Block(.bullet, "One"))
        for _ in 0..<5 { page.pressTab(isBackwards: false) }
        #expect(page.block.level == 2)
        for _ in 0..<5 { page.pressTab(isBackwards: true) }
        #expect(page.block.level == 0)
    }

    @Test func tabInCodeIsFourSpaces() {
        var page = page(Block(.code))
        page.pressTab(isBackwards: false)
        #expect(page.block.text.string == "    ")
    }

    // MARK: Commands

    @Test func codeTakesOverAnEmptyLineAndGoesBelowAnother() {
        var empty = page(Block(.body))
        empty.setKind(.code)
        #expect(outline(empty) == ["code "])
        var written = page(Block(.body, "One"))
        written.setKind(.code)
        #expect(outline(written) == ["body One", "code "])
        #expect(written.index == 1)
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

    @Test(arguments: [("# ", Block.Kind.title), ("## ", .subtitle), ("### ", .heading), ("#### ", .strong), ("- ", .bullet), ("```", .code)])
    func lineShortcuts(typed: String, kind: Block.Kind) {
        var page = page(Block(.body))
        type(typed, into: &page)
        #expect(outline(page) == ["\(kind) "])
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
        var code = self.page(Block(.code))
        code.insert("a\nb")
        #expect(outline(code) == ["code a\nb"])
    }

    // MARK: New lines

    @Test func aLineOpensAnywhereOnThePage() {
        for index in 0...2 {
            var page = page(Block(.title, "One"), Block(.code, "Two"))
            page.openLine(at: index)
            #expect(page.blocks.count == 3 && page.index == index && page.block.kind == .body && page.block.text.isEmpty)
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
        page.openLine(at: 0)
        page.removeBlank(page.focus)
        #expect(outline(page) == ["title One", "body Two"] && page.index == 0 && page.selection == 0..<0)
        page.removeBlank(page.focus)
        #expect(page.blocks.count == 2)
        // The caret needs a line to be in.
        var only = Page([Block(.title)])
        only.removeBlank(only.focus)
        #expect(only.blocks.count == 1)
    }

    @Test func aLineOpenedInAListOrBoxIsPartOfIt() {
        var bullet = Block(.bullet, "Two", decoration: .block)
        bullet.level = 1
        var page = page(Block(.bullet, "One", decoration: .block), bullet, Block(.body, "Three"))
        page.openLine(at: 2)
        #expect(page.block.kind == .body && page.block.decoration == nil)
        page.openLine(at: 1)
        #expect(page.block.kind == .bullet && page.block.level == 1 && page.block.decoration == .block)
    }

    @Test func movingABlockKeepsTheCaretInItsLine() {
        let one = Block(.title, "One"), two = Block(.body, "Two"), three = Block(.bullet, "Three")
        var page = page(one, two, three)
        page.move(one.id, to: 2)
        #expect(outline(page) == ["body Two", "bullet Three", "title One"] && page.focus == one.id)
        page.move(three.id, to: 0)
        #expect(outline(page) == ["bullet Three", "body Two", "title One"] && page.focus == one.id)
        page.move(two.id, to: 9)
        #expect(outline(page) == ["bullet Three", "title One", "body Two"])
    }

    // MARK: Separators

    @Test func aSeparatorTakesOverAnEmptyLineAndTypingGoesOnUnderIt() {
        var page = page(Block(.title, "One"))
        page.pressReturn()
        page.insertSeparator(.heavy)
        #expect(outline(page) == ["title One", "separator ", "body "])
        #expect(page.blocks[1].weight == .heavy && page.index == 2)
        page.pressBackspaceAtStart()
        #expect(outline(page) == ["title One", "body "])
        #expect(page.index == 1)
    }

    @Test func aSeparatorGoesBelowALineOrAboveItFromItsStart() {
        var below = page(Block(.body, "One"), Block(.body, "Two"))
        below.insertSeparator(.light)
        #expect(outline(below) == ["body One", "separator ", "body ", "body Two"])
        var above = page(Block(.body, "One"), caret: 0)
        above.insertSeparator(.light)
        #expect(outline(above) == ["separator ", "body One"])
        #expect(above.index == 1)
    }

    @Test func deleteTakesAwayASeparatorBelow() {
        var page = page(Block(.body, "One"), .separator(.regular), Block(.body, "Two"))
        page.pressDeleteAtEnd()
        #expect(outline(page) == ["body One", "body Two"])
    }

    @Test(arguments: ["---", "—-"])
    func dashesMakeASeparator(typed: String) {
        var page = page(Block(.body))
        type(typed, into: &page)
        #expect(outline(page) == ["separator ", "body "])
    }

    @Test func theCaretAlwaysHasALineToBeIn() {
        var only = page(.separator(.regular))
        #expect(outline(only) == ["separator ", "body "] && only.index == 1)
        only = page(.separator(.regular), Block(.body, "One"), .separator(.regular))
        #expect(only.index == 1 && only.line(1, from: 1) == nil)
        only.select(below: 2)
        #expect(outline(only).last == "body " && only.index == 3)
    }

    // MARK: Menu

    @Test func menuFindsNamesFirstThenOtherWords() {
        #expect(EditorCommand.matching("") == EditorCommand.allCases)
        #expect(EditorCommand.matching("b") == [.body, .bullet, .block, .bold, .focus])
        #expect(EditorCommand.matching("code") == [.code, .inlineCode])
        #expect(EditorCommand.matching("H2") == [.subtitle])
        #expect(EditorCommand.matching("list") == [.bullet])
        #expect(EditorCommand.matching("quote") == [.focus])
        #expect(EditorCommand.matching("sep") == [.separator, .extraLightSeparator, .lightSeparator, .heavySeparator])
        #expect(EditorCommand.matching("zzz").isEmpty)
    }

    // MARK: Spacing

    @Test func headingsKeepToTheirOwnSpace() {
        let tuning = PageTuning()
        let places = PageMetrics([Block(.title), Block(.body), Block(.body), Block(.heading), Block(.bullet), Block(.bullet)], tuning).places
        #expect(places.map(\.above) == [0, 10, 10, 20, 8, 4])
    }

    @Test func separatorsKeepToTheirOwnSpace() {
        let places = PageMetrics([Block(.title), .separator(.light), Block(.title), Block(.body)], PageTuning()).places
        #expect(places.map(\.above) == [0, 16, 16, 10])
    }

    @Test func savedTuningOutlivesANewValue() throws {
        var tuning = PageTuning()
        tuning.title.size = 30
        tuning.springDuration = 0.3
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(tuning)) as? [String: Any])
        json["caretGlide"] = nil
        #expect(PageTuning(saved: try JSONSerialization.data(withJSONObject: json)) == tuning)
    }

    @Test func neighboursWithTheSameDecorationShareIt() {
        let blocks = [Block(.body, "a", decoration: .block), Block(.body, "b", decoration: .block), Block(.body, "c"), Block(.body, "d", decoration: .focus)]
        let metrics = PageMetrics(blocks, PageTuning())
        #expect(metrics.groups == [
            .init(id: .init(decoration: .block, first: blocks[0].id), blocks: 0..<2),
            .init(id: .init(decoration: .focus, first: blocks[3].id), blocks: 3..<4)
        ])
        #expect(metrics.places.map(\.above) == [10, 10, 20, 10])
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
            let look = TextLook(style: PageTuning().style(kind, face), ink: .white, pill: .white)
            let mixed = RichText(text) + RichText(text.isEmpty ? "" : "code", .code)
            for text in [RichText(text), mixed] {
                let typeset = Typeset.text(text, look, width: 504)
                let view = BlockTextView(id: UUID(), editor: PageEditor(Card(dueOn: .now), side: .front), isCode: false)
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
}
