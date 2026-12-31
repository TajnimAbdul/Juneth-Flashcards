import AppKit
import SwiftMath
import SwiftUI

/// Checks LaTeX without drawing it.
nonisolated enum Latex {
    /// What's wrong with it, in a few words. `nil` if it can be drawn, or there's nothing there yet.
    static func problem(in latex: String) -> String? {
        var error: NSError?
        let list = MTMathListBuilder.build(fromString: latex, error: &error)
        if let error { return error.localizedDescription }
        return list == nil ? "It can’t be drawn" : nil
    }
}

/// An equation that's been set, ready to be drawn.
struct EquationArt {
    let width: CGFloat
    /// How far it reaches above and below the line that letters stand on.
    let ascent: CGFloat
    let descent: CGFloat
    /// Draws it in a flipped context, from the left end of the line that letters stand on.
    private let paint: (CGPoint) -> Void

    var height: CGFloat { ascent + descent }

    func draw(at start: CGPoint, scale: CGFloat = 1, in context: CGContext) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        context.saveGState()
        context.translateBy(x: start.x, y: start.y)
        context.scaleBy(x: scale, y: scale)
        paint(.zero)
        context.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Setting

    private struct Key: Hashable {
        let latex: String
        let size: CGFloat
        let ink: RGB
        let isInline: Bool
    }

    /// `nil` stands for LaTeX that can't be drawn, so that it isn't tried again and again.
    private static var cache: [Key: EquationArt?] = [:]
    /// Room around it, as letters can reach out of their own space.
    private static let overhang: CGFloat = 6

    /// `nil` if it's empty or there's a mistake in it.
    /// - Parameter isInline: Sets it to go in a line of text.
    static func drawn(_ latex: String, size: CGFloat, ink: RGB, isInline: Bool) -> EquationArt? {
        guard latex.contains(where: { !$0.isWhitespace }) else { return nil }
        let key = Key(latex: latex, size: size, ink: ink, isInline: isInline)
        if let known = cache[key] { return known }
        // Every letter typed adds one.
        if cache.count > 400 { cache.removeAll() }
        let art = set(key)
        cache[key] = .some(art)
        return art
    }

    private static func set(_ key: Key) -> EquationArt? {
        var equation = MathImage(
            latex: key.latex, fontSize: key.size, textColor: key.ink.nsColor, labelMode: key.isInline ? .text : .display, textAlignment: .left
        )
        equation.contentInsets = MTEdgeInsets(top: overhang, left: overhang, bottom: overhang, right: overhang)
        let (error, image, layout) = equation.asImage()
        guard error == nil, let image, let layout, image.size.width > 2 * overhang else { return nil }
        // Drawn afresh each time, or a small bitmap of it would be enlarged.
        image.cacheMode = .never
        // It's put in the middle of a height that's rounded up, and of half a line at least.
        let set = max(layout.ascent + layout.descent, key.size / 2)
        let baseline = image.size.height - overhang - layout.descent - (image.size.height - 2 * overhang - set) / 2
        return EquationArt(width: image.size.width - 2 * overhang, ascent: layout.ascent, descent: layout.descent) { start in
            image.draw(
                in: CGRect(origin: CGPoint(x: start.x - overhang, y: start.y - baseline), size: image.size),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
            )
        }
    }

    /// As it is in an equation block.
    static func block(_ latex: String, ink: RGB) -> EquationArt? {
        drawn(latex, size: PageStyle.equationSize, ink: ink, isInline: false)
    }

    /// The least an equation block takes up, so that an empty one can still be clicked.
    static let leastHeight: CGFloat = PageStyle.body.lineHeight

    /// Shows the LaTeX itself, for when it can't be drawn.
    static func source(_ latex: String, size: CGFloat, ink: RGB) -> EquationArt {
        let font = TextStyle(face: .mono, size: (size * 0.85).rounded(), weight: .regular, lineHeight: size).nsFont
        // On one line, whatever is in it.
        let words = latex.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let text = NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: ink.nsColor])
        let bounds = text.size()
        return EquationArt(width: ceil(bounds.width), ascent: font.ascender, descent: -font.descender) { start in
            text.draw(at: CGPoint(x: start.x, y: start.y - font.ascender))
        }
    }

    /// An empty box, where there's no LaTeX yet.
    static func blank(size: CGFloat, ink: RGB) -> EquationArt {
        EquationArt(width: size, ascent: size * 0.75, descent: size * 0.1) { start in
            let box = CGRect(x: start.x + 1, y: start.y - size * 0.75, width: size - 2, height: size * 0.85)
            let path = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
            path.setLineDash([2.5, 2], count: 2, phase: 0)
            ink.nsColor.setStroke()
            path.stroke()
        }
    }
}

/// An equation in a line of text. `PillFragment` draws it, and this only keeps its place.
final class InlineEquation: NSTextAttachment {
    let latex: String
    let art: EquationArt
    /// Whether it needs more room than its line has.
    let isTall: Bool

    /// How far the letters of its line are raised as they're drawn.
    private let lift: CGFloat
    /// Kept clear above and below one that's taller than its line.
    private static let clearance: CGFloat = 2
    /// Kept clear on both sides, or a comma would touch a fraction before it.
    static let side: CGFloat = 1.5

    /// - Parameter isBlock: Sets it as an equation block, for one that has a line to itself.
    init(_ latex: String, _ look: TextLook, ink: RGB, isBlock: Bool = false) {
        self.latex = latex
        let size = isBlock ? PageStyle.equationSize : look.equationSize
        if latex.allSatisfy(\.isWhitespace) {
            art = .blank(size: size, ink: look.faded)
        } else {
            art = .drawn(latex, size: size, ink: ink, isInline: !isBlock) ?? .source(latex, size: size, ink: look.faded)
        }
        lift = look.lift
        isTall = isBlock || art.ascent > look.baseline || art.descent > look.style.lineHeight - look.baseline
        super.init(data: nil, ofType: nil)
        // Without one, the system draws an icon of a document.
        let image = NSImage(size: CGSize(width: 1, height: 1))
        // VoiceOver reads this in its place.
        image.accessibilityDescription = "equation, \(latex.isEmpty ? "empty" : Latex.spoken(latex))"
        self.image = image
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// One wider than the page is made to fit.
    func scale(in container: NSTextContainer?) -> CGFloat {
        guard let width = container.map({ $0.size.width - 2 * Self.side }), width > 1, art.width > width else { return 1 }
        return width / art.width
    }

    /// Asks for the room it takes up once its line has been raised.
    override func attachmentBounds(
        for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?,
        proposedLineFragment: CGRect, position: CGPoint
    ) -> CGRect {
        let scale = scale(in: textContainer), clearance = isTall ? Self.clearance : 0
        let above = art.ascent * scale + clearance + lift, below = max(0, art.descent * scale + clearance - lift)
        return CGRect(x: 0, y: -below, width: art.width * scale + 2 * Self.side, height: isTall ? above + below : 1)
    }

    override func image(
        for bounds: CGRect, attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?
    ) -> NSImage? { image }

    override func viewProvider(
        for parentView: NSView?, location: any NSTextLocation, textContainer: NSTextContainer?
    ) -> NSTextAttachmentViewProvider? { nil }
}

// MARK: - On a page

/// An equation block: the equation in the middle of the page, and under it, while the caret is in it, its LaTeX.
struct EquationBlock<Source: View>: View {
    let id: Block.ID
    let latex: String
    let palette: CardPalette
    /// Whether its LaTeX shows.
    var isOpen = false
    /// Set while the page is being written on, where an empty one still has to be found.
    var editor: PageEditor?
    var select: () -> Void = {}
    @ViewBuilder let source: Source

    /// Stays while what's typed can't be drawn, which it often can't until it's finished.
    @State private var lastDrawn: String?

    var body: some View {
        let art = EquationArt.block(latex, ink: palette.font)
        VStack(spacing: 0) {
            Group {
                if let art {
                    EquationFrame(art: art).transition(.identity)
                } else if latex.allSatisfy(\.isWhitespace) {
                    Text(editor != nil ? "Equation" : "")
                        .font(Font(PageStyle.style(.body, .system).nsFont))
                        .foregroundStyle(palette.ink.opacity(0.4))
                        .frame(maxWidth: .infinity, minHeight: EquationArt.leastHeight)
                        .accessibilityHidden(true)
                        .transition(.identity)
                } else if isOpen, let last = lastDrawn.flatMap({ EquationArt.block($0, ink: palette.font) }) {
                    EquationFrame(art: last).opacity(0.35).transition(.identity)
                } else {
                    EquationFrame(art: .source(latex, size: PageStyle.equationSize, ink: palette.faded)).transition(.identity)
                }
            }
            .contentShape(.rect)
            .selectsBlocks(editor) { _ in select() }
            .accessibilityElement()
            .accessibilityLabel("Equation, \(Latex.spoken(latex))")
            .accessibilityHidden(latex.isEmpty && editor == nil)
            .accessibilityAddTraits(.isStaticText)
            .selectable(id, editor, select: select)
            source
        }
        .onChange(of: latex, initial: true) { if art != nil || latex.isEmpty { lastDrawn = latex } }
    }

}

/// Draws an equation in the middle of the width on offer, smaller if it doesn't fit.
private struct EquationFrame: View {
    let art: EquationArt

    private static let overhang: CGFloat = 8

    var body: some View {
        Room(art: art) {
            Canvas { context, size in
                let scale = Room.scale(art, size.width - 2 * Self.overhang)
                let start = CGPoint(x: (size.width - art.width * scale) / 2, y: (size.height - art.height * scale) / 2 + art.ascent * scale)
                context.withCGContext { art.draw(at: start, scale: scale, in: $0) }
            }
            .padding(-Self.overhang)
        }
    }

    private struct Room: Layout {
        let art: EquationArt

        static func scale(_ art: EquationArt, _ width: CGFloat) -> CGFloat { art.width > width && width > 0 ? width / art.width : 1 }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? art.width
            return CGSize(width: width, height: max(EquationArt.leastHeight, ceil(art.height * Self.scale(art, width))))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for subview in subviews { subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
        }
    }
}

// MARK: - In a title

/// The name of a card, or another line of it, with any equations in it drawn.
struct CardTitle: View {
    let title: RichText
    let style: TextStyle
    /// About how much room there is across. The equations can't wrap, nor be shrunk by the system along with the words.
    let width: CGFloat
    /// One line is always as tall as any other, as a tall equation would push things out of place.
    let lines: Int

    init(card: Card, style: TextStyle, width: CGFloat = 200, lines: Int = 1) { self.init(text: card.richTitle, style: style, width: width, lines: lines) }

    init(text: RichText, style: TextStyle, width: CGFloat = 200, lines: Int = 1) { (title, self.style, self.width, self.lines) = (text, style, width, lines) }

    private static let smallest: CGFloat = 0.6

    var body: some View {
        if title.hasEquation {
            let style = fitted(title)
            title.runs.reduce(Text(verbatim: "")) { Text("\($0)\(part($1, style))") }
                .textStyle(style)
                .minimumScaleFactor(1)
                // Given less room than it needs, it would be cut off after the first line instead of shrinking.
                .fixedSize(horizontal: false, vertical: lines > 1)
                .frame(height: lines == 1 ? self.style.lineHeight : nil)
                .accessibilityLabel(title.spoken)
        } else {
            Text(title.string.trimmingCharacters(in: .whitespacesAndNewlines)).textStyle(style)
        }
    }

    /// Smaller if the title wouldn't fit in more than one line, as the system does for one with only words.
    private func fitted(_ title: RichText) -> TextStyle {
        guard lines > 1 else { return style }
        let length = title.runs.reduce(0) { length, run in
            length + (art(run, style)?.width ?? NSAttributedString(string: run.text, attributes: [.font: style.nsFont]).size().width)
        }
        // A little smaller on one line reads better than an equation on the next. Lines seldom break right at their end.
        let onOneLine = (width - 8) / max(length, 1)
        let scale = max(Self.smallest, min(1, onOneLine >= 0.75 ? onOneLine : width * (CGFloat(lines) - 0.4) / length))
        var style = style
        style.size = (style.size * scale).rounded()
        style.lineHeight = (style.lineHeight * scale).rounded()
        return style
    }

    /// `nil` for words, and for an equation that can't be drawn or would be too small to read.
    private func art(_ run: RichText.Run, _ style: TextStyle) -> EquationArt? {
        guard run.isEquation else { return nil }
        let size = TextLook.equationSize(style)
        guard let art = EquationArt.drawn(run.text, size: size, ink: .white, isInline: true) else { return nil }
        let most = CGSize(width: width - 4, height: style.lineHeight * (lines == 1 ? 1 : 1.7))
        let scale = min(1, most.width / art.width, most.height / art.height)
        if scale == 1 { return art }
        return size * scale < 6 ? nil : EquationArt.drawn(run.text, size: size * scale, ink: .white, isInline: true)
    }

    private func part(_ run: RichText.Run, _ style: TextStyle) -> Text {
        guard let art = art(run, style) else { return Text(verbatim: run.text) }
        let room: CGFloat = 1
        let image = NSImage(size: CGSize(width: art.width + 2 * room, height: ceil(art.height) + 2 * room), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            art.draw(at: CGPoint(x: room, y: room + art.ascent), in: context)
            return true
        }
        // Takes the colour of the words around it.
        image.isTemplate = true
        return Text(Image(nsImage: image)).baselineOffset(art.ascent - ceil(art.height) - room)
    }
}
