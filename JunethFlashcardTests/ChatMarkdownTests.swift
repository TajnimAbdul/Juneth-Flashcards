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

    /// What the learner writes stays as it is, but for code and equations.
    @Test func whatTheLearnerSaid() {
        typealias Span = ChatMarkdown.Span
        #expect(ChatMarkdown.saidParts(of: "# not *a* heading\n- 2 * 3\n\n1. `x_1` is $x^2$, for $5 and \\(y\\)") == [.paragraph([
            Span(text: "# not *a* heading\n- 2 * 3\n\n1. "), Span(text: "x_1", kind: .code), Span(text: " is "), Span(text: "x^2", kind: .equation),
            Span(text: ", for $5 and "), Span(text: "y", kind: .equation)
        ])])
        #expect(ChatMarkdown.saidParts(of: "Why?\n```swift\nlet x = 1\n\n// $y$\n```\nor\n$$\nx = 1\n$$") == [
            .paragraph([Span(text: "Why?")]), .code("let x = 1\n\n// $y$"), .paragraph([Span(text: "or")]), .equation("x = 1")
        ])
        // On one line, it's code in a line.
        #expect(ChatMarkdown.saidParts(of: "``` a").count == 1 && ChatMarkdown.saidParts(of: "  \n").isEmpty == false)
    }

    @Test(arguments: Typeface.allCases) func itIsSetLikeTheCard(face: Typeface) {
        let look = ChatLook(StudyPalette(card: CardPalette(CardStyle(), .light, isPlain: true)), face)
        #expect(look.body == PageStyle.style(.body, face))
        let text = ChatTypeset.text("Words\n\n# Title\n\n```\ncode\n```", look)
        let sizes = ["Words", "Title", "code"].map { word in
            (text.attribute(.font, at: (text.string as NSString).range(of: word).location, effectiveRange: nil) as? NSFont).map { Double($0.pointSize) } ?? 0
        }
        #expect(sizes == [PageStyle.body.size, PageStyle.heading.size, 13.0])
        #expect(ChatLook(.light).typeface == .cardDefault)
        // A drawing as wide as the tutor is told it can be, in the narrowest panel.
        let drawing = (String(repeating: "-", count: 46) as NSString).size(withAttributes: [.font: look.code.nsFont]).width
        #expect(drawing <= 440 - 2 * (TutorPanel.margin + 5) - 20)
    }

    /// None of its lines may be cut off at the edge of the text, nor stop short beside a taller cell.
    @Test(arguments: [1, 2, 3, 5], [376, 401.5]) func aTableHasAllItsBorders(columns: Int, width: CGFloat) async throws {
        func row(_ text: String) -> String { "|" + String(repeating: " \(text) |", count: columns) }
        let table = [row("Area"), row("---"), row("Read"), "| Web |" + String(repeating: " More of it than goes in a line |", count: columns - 1)].joined(separator: "\n")
        let look = ChatLook(StudyPalette(card: CardPalette(CardStyle(), .light, isPlain: true)), .serif)
        let view = ChatText(markdown: table, look: look).frame(width: width).padding(20).frame(maxHeight: .infinity, alignment: .top).background(.white)
        let image = try await Snapshot.draw(view, CGSize(width: width + 40, height: 300), .light, name: "table-\(columns)-\(width)")
        let scale = CGFloat(image.pixelsWide) / (width + 40)
        func darkness(_ x: Int, _ y: Int) -> CGFloat { 1 - (image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.greenComponent ?? 1) }
        /// How much ink there is across an edge, along a line through the cells' top padding, where there are no words.
        func ink(around x: CGFloat, _ y: Int) -> CGFloat {
            (Int((x - 3) * scale)...Int((x + 3) * scale)).map { darkness($0, y) }.reduce(0, +)
        }
        // The bottom of the table is the last line across it.
        let middle = Int((20 + width / 2 / CGFloat(columns)) * scale)
        let bottom = try #require((0..<image.pixelsHigh).last { darkness(middle, $0) > 0.02 })
        let y = bottom - Int(4 * scale)
        let left = ink(around: 20, y), right = ink(around: 20 + width, y)
        #expect(left > 0.05)
        #expect(abs(left - right) < left * 0.3, "\(left) on the left, \(right) on the right")
    }
}
