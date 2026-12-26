import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

/// What VoiceOver gets from a card, and what it's told while one is written on.
@MainActor
struct VoiceOverTests {
    // MARK: Equations

    private nonisolated static let equations = [
        ("x^2", "x squared"), ("x^3 + 10y", "x cubed plus 10 y"), (#"\frac12"#, "1 over 2"),
        (#"\frac{-b \pm \sqrt{b^2-4ac}}{2a}"#, "the fraction minus b plus or minus the square root of b squared minus 4 a c, end root, over 2 a, end fraction"),
        (#"\sum_{i=0}^{n} i^2"#, "the sum from i equals 0 to n, i squared"),
        (#"\int_0^\infty x\,dx"#, "the integral from 0 to infinity, x d x"),
        (#"\lim_{h \to 0} f(h)"#, "the limit as h to 0, f ( h )"),
        (#"O(n \log n)"#, "O ( n log n )"), (#"\log_2 n"#, "log base 2 n"), ("x_i^2", "x sub i squared"), ("f'(x)", "f prime ( x )"),
        (#"\begin{pmatrix} 1 & 2 \\ 3 & 4 \end{pmatrix}"#, "( row 1: 1, 2; row 2: 3, 4 )"),
        (#"x \text{ if even}"#, "x if even"), (#"\binom{n}{k}"#, "n choose k"), (#"\vec{F} = m\vec{a}"#, "F vector equals m a vector"),
        (#"\sqrt[3]{x}"#, "the cube root of x"), (#"P(A \mid B)"#, "P ( A given B )"), ("3.14", "3.14"), (#"\frac{"#, #"\frac{"#), ("", "")
    ]

    @Test(arguments: equations) func equationsAreReadOut(latex: String, words: String) {
        #expect(Latex.spoken(latex) == words)
    }

    /// Whatever is there halfway through typing it.
    @Test(arguments: equations.map(\.0)) func halfAnEquationIsReadOutToo(latex: String) {
        for index in latex.indices { #expect(!Latex.spoken(String(latex[...index])).isEmpty) }
    }

    // MARK: Blocks

    @Test func blocksSayWhatTheyAre() {
        var bullet = Block(.bullet, RichText(runs: [.init(text: "Add "), .equation("x^2")]), decoration: .focus)
        #expect(bullet.spoken == "Bullet, focus, Add x squared" && bullet.spokenKind == "Bullet, focus")
        bullet.level = 1
        bullet.decoration = nil
        #expect(bullet.spoken == "Bullet, level 2, Add x squared")
        #expect(Block(.body, "Text", decoration: .block).spoken == "Block, Text")
        #expect(Block(.body, "Text").spoken == "Text" && Block(.heading, "Text").spoken == "Text")
        #expect(Block(.code, "x = 1").spoken == "Code, x = 1")
    }

    // MARK: Writing

    private final class Listener { var heard: [String] = [] }

    private func editor(_ blocks: Block...) -> (PageEditor, Listener) {
        var card = Card(dueOn: .now)
        card[.front] = blocks
        let editor = PageEditor(card, side: .front), listener = Listener()
        editor.announce = { listener.heard.append($0) }
        return (editor, listener)
    }

    @Test func changesToALineAreAnnounced() {
        let (editor, listener) = editor(Block(.title, "Q"))
        for letter in "\n- " { editor.type(String(letter)) }
        #expect(listener.heard == ["Bullet"])
        editor.type("a")
        editor.toggle(.bold)
        editor.toggle(.bold)
        #expect(listener.heard.suffix(2) == ["Bold on", "Bold off"])
        for letter in "\n\n" { editor.type(String(letter)) }
        #expect(listener.heard.last == "Body")
        for letter in "---" { editor.type(String(letter)) }
        #expect(listener.heard.last == "Separator, selected")
    }

    @Test func theMenuIsReadOut() {
        let (editor, listener) = editor(Block(.title))
        editor.type("/")
        #expect(listener.heard == ["Code block, 1 of 12"])
        editor.type("s")
        #expect(listener.heard.last == "Separator, 1 of 5")
    }

    @Test func selectedBlocksAreCounted() {
        let (editor, listener) = editor(Block(.title, "Q"), Block(.body, "One"), .separator(.light))
        editor.extendBlocks(.down)
        editor.extendBlocks(.down)
        #expect(listener.heard == ["Body, One, 2 blocks selected", "Separator, 3 blocks selected"])
        editor.extendBlocks(.up)
        editor.deselectBlocks()
        #expect(listener.heard.last == "Nothing selected")
        editor.extendBlocks(.down)
        editor.deleteBlocks()
        #expect(listener.heard.last == "2 blocks deleted")
    }

    @Test func everythingThePointerDoesHasAnAction() throws {
        let line = Block(.body, RichText(runs: [.init(text: "So "), .equation("x^2")]))
        let (editor, listener) = editor(Block(.title, "Q"), line, Block(.bullet, "Two"), Block(.image, "") )
        func actions(_ id: Block.ID) -> [String] { editor.actions(for: id).map(\.name) }
        func act(_ name: String, on id: Block.ID) throws { try #require(editor.actions(for: id).first { $0.name == name }).run() }
        #expect(actions(editor.page.blocks[0].id).isEmpty)
        #expect(actions(line.id) == ["Edit equation x squared", "Move down", "Delete body"])
        try act("Move down", on: line.id)
        #expect(editor.page.blocks[2].id == line.id && listener.heard == ["Moved to line 3 of 4"])
        #expect(actions(line.id) == ["Edit equation x squared", "Move up", "Move down", "Delete body"])
        try act("Edit equation x squared", on: line.id)
        #expect(editor.equation?.latex == "x^2")
        editor.closeEquation()
        try act("Delete body", on: line.id)
        #expect(editor.page.blocks.count == 3 && listener.heard.last == "Deleted")
        editor.undo()
        #expect(editor.page.blocks.count == 4)
    }

    /// Goes through the window as VoiceOver does.
    @Test func everyBlockIsThereOnceWhileWriting() async throws {
        FontLibrary.registerBundledFonts()
        var card = Card(dueOn: .now)
        card[.front] = [Block(.title, "Q"), Block(.body, "Text", decoration: .focus), .separator(.regular), Block(.equation, "x^2"), .image(Picture(file: "x.png", width: 100, height: 50))]
        let deck = Deck(title: "Deck", cards: [card]), editor = PageEditor(card, side: .front)
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 700, height: 700), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Flashcard(card: card, deck: deck, isFlipped: false, room: 700, editor: editor))
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(500))

        func labels(_ element: Any) -> [String] {
            let element = element as AnyObject
            let label = (element.accessibilityLabel?() ?? nil) ?? ""
            return [label] + (element.accessibilityChildren?() ?? []).flatMap(labels)
        }
        let found = labels(try #require(window.contentView)).filter { !$0.isEmpty }
        #expect(found.filter { ["Title", "Body, focus", "Separator", "Equation, x squared", "Image"].contains($0) } == ["Title", "Body, focus", "Separator", "Equation, x squared", "Image"])
    }
}
