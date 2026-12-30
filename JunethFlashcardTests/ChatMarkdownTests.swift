import AppKit
import Testing
@testable import JunethFlashcard

/// Reads what the tutor writes.
struct ChatMarkdownTests {
    private typealias Span = ChatMarkdown.Span

    private func spans(_ text: String) -> [Span] { ChatMarkdown.spans(in: text) }

    @Test func wordsHaveStyles() {
        #expect(spans("a **b** *c* `d*e*` _f_") == [
            Span(text: "a "), Span(text: "b", isBold: true), Span(text: " "), Span(text: "c", isItalic: true), Span(text: " "),
            Span(text: "d*e*", kind: .code), Span(text: " "), Span(text: "f", isItalic: true)
        ])
        #expect(spans("**a *b***") == [Span(text: "a ", isBold: true), Span(text: "b", isBold: true, isItalic: true)])
        for plain in ["2 * 3 * 4", "snake_case_name", "a ** b", "*", "**half", "`open"] { #expect(spans(plain) == [Span(text: plain)], "\(plain)") }
        #expect(spans(#"\*not\* \$5"#) == [Span(text: "*not* $5")])
    }

    @Test func mathsIsFoundAndMoneyIsnt() {
        #expect(spans("So $x^2$, \\(y\\) and $$z$$.") == [
            Span(text: "So "), Span(text: "x^2", kind: .equation), Span(text: ", "), Span(text: "y", kind: .equation), Span(text: " and "),
            Span(text: "z", kind: .equation), Span(text: ".")
        ])
        #expect(spans("It costs $5 and $6 more") == [Span(text: "It costs $5 and $6 more")])
        #expect(spans("**$O(n)$ time**") == [Span(text: "O(n)", kind: .equation, isBold: true), Span(text: " time", isBold: true)])
    }

    @Test func linksOnlyGoToWebsites() throws {
        let url = try #require(URL(string: "https://a.com/b_c?d=1"))
        #expect(spans("[here](https://a.com/b_c?d=1)!") == [Span(text: "here", kind: .link(url)), Span(text: "!")])
        #expect(spans("See https://a.com/b_c?d=1.") == [Span(text: "See "), Span(text: "https://a.com/b_c?d=1", kind: .link(url)), Span(text: ".")])
        for text in ["[x](javascript:alert(1))", "[x](file:///etc)"] {
            #expect(spans(text).allSatisfy { if case .link = $0.kind { false } else { true } }, "\(text)")
        }
    }

    @Test func linesHaveKinds() {
        let parts = ChatMarkdown.parts(of: """
        ## Title
        One line
        and another

        - a
          goes on
          - b
        2. c

        > quoted
        > twice

        ---
        ```swift
        let x = 1

        $y$
        ```
        $$
        x = 1
        $$
        """)
        #expect(parts == [
            .heading(2, [Span(text: "Title")]), .paragraph([Span(text: "One line\nand another")]),
            .item(level: 0, mark: nil, [Span(text: "a\ngoes on")]), .item(level: 1, mark: nil, [Span(text: "b")]), .item(level: 0, mark: "2.", [Span(text: "c")]),
            .quote([Span(text: "quoted\ntwice")]), .rule, .code("let x = 1\n\n$y$"), .equation("x = 1")
        ])
    }

    @Test func tablesHaveCells() {
        let parts = ChatMarkdown.parts(of: "Look:\n| Room | $a|b$ |\n|---|:-:|\n| 1 | `x|y` |\n| 2 |\n\nDone")
        #expect(parts == [
            .paragraph([Span(text: "Look:")]),
            .table(header: [[Span(text: "Room")], [Span(text: "a|b", kind: .equation)]], rows: [[[Span(text: "1")], [Span(text: "x|y", kind: .code)]], [[Span(text: "2")], []]]),
            .paragraph([Span(text: "Done")])
        ])
    }

    /// Whatever is there halfway through writing it, it can be read and set.
    @Test @MainActor func halfAnAnswerIsFineToo() {
        FontLibrary.registerBundledFonts()
        let whole = "# T\n**bold *and* $x^{2}$** then\n\n1. `a`\n   - b $\\frac{1}{2}$\n\n| a | b |\n|---|---|\n| $x$ | **y** |\n\n```\ncode | $\n```\n$$\n\\sum_{i=0}^n i\n$$\n[l](https://a.com) > q\n> z ~ \\"
        let look = ChatLook(.light)
        for end in whole.indices {
            let half = String(whole[..<end])
            #expect(ChatTypeset.text(half, look).length >= 0)
        }
        let view = ChatText.AnswerView()
        view.show(whole, look)
        #expect(view.height(for: 380) > 200)
        // Random pieces of it, in any order.
        var random = SystemRandomNumberGenerator()
        let pieces = ["**", "*", "_", "`", "```\n", "$", "$$", "\n", "|", "|---|\n", "\\", "\\(", "\\)", "[", "](", ")", "- ", "1. ", "> ", "# ", "a", " ", "é", "https://x.y", "\\[", "\\]", "\t"]
        for _ in 0..<3000 {
            let text = (0..<Int.random(in: 1...14, using: &random)).map { _ in pieces.randomElement(using: &random)! }.joined()
            _ = ChatMarkdown.parts(of: text)
        }
    }

    /// Equations are copied and quoted as LaTeX.
    @Test @MainActor func aSelectionKeepsItsEquations() {
        FontLibrary.registerBundledFonts()
        let view = ChatText.AnswerView()
        view.show("It takes $O(n)$ **time**.\n\n- one", ChatLook(.dark))
        view.setSelectedRange(NSRange(location: 0, length: view.string.utf16.count))
        #expect(view.selectedText == "It takes $O(n)$ time.\n•\tone")
        view.setSelectedRange(NSRange(location: 0, length: 0))
        #expect(view.selectedText == nil)
    }

    /// The room at the ends of its pill is only there to be seen.
    @Test @MainActor func codeInALineIsCopiedAsItWasWritten() {
        FontLibrary.registerBundledFonts()
        let view = ChatText.AnswerView()
        view.show("Use `ORDER BY`, or `=`.", ChatLook(.light))
        view.setSelectedRange(NSRange(location: 0, length: view.string.utf16.count))
        #expect(view.selectedText == "Use ORDER BY, or =.")
    }
}
