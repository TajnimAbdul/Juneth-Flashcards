import AppKit
import SwiftUI

/// Sets the tutor's answer as one text, so that any part of it can be selected.
enum ChatTypeset {
    /// The LaTeX of an equation, which is what's copied and quoted.
    static let latex = NSAttributedString.Key("me.abdul.tajnim.JunethFlashcard.latex")
    /// The colour of the pill behind code in a line.
    static let pill = NSAttributedString.Key("me.abdul.tajnim.JunethFlashcard.chatPill")
    /// The room at the ends of a pill, which isn't part of the text.
    private static let pillEnd = NSAttributedString.Key("me.abdul.tajnim.JunethFlashcard.chatPillEnd")
    private static let pillRoom: CGFloat = 4.5
    private static let longestUnbroken = 24

    private static let gap: CGFloat = 12

    /// - Parameters:
    ///   - hasLinks: Without them, they're words like any other.
    ///   - isSaid: For what the learner wrote, where only code and equations are read as Markdown.
    static func text(_ markdown: String, _ look: ChatLook, hasLinks: Bool = true, isSaid: Bool = false) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let parts = isSaid ? ChatMarkdown.saidParts(of: markdown) : ChatMarkdown.parts(of: markdown)
        for (index, part) in parts.enumerated() {
            let isLast = index == parts.count - 1
            result.append(set(part, look, before: isLast ? nil : parts[index + 1], isSaid: isSaid))
        }
        // The last line's own break would leave room under it.
        if !hasLinks {
            result.enumerateAttribute(.link, in: NSRange(location: 0, length: result.length)) { value, range, _ in
                guard value != nil else { return }
                result.removeAttribute(.link, range: range)
                result.addAttribute(.foregroundColor, value: look.ink.nsColor, range: range)
            }
        }
        if result.string.hasSuffix("\n"), !(parts.last?.isBoxed ?? false) { result.deleteCharacters(in: NSRange(location: result.length - 1, length: 1)) }
        return result
    }

    // MARK: Parts

    private static func set(_ part: ChatMarkdown.Part, _ look: ChatLook, before next: ChatMarkdown.Part?, isSaid: Bool = false) -> NSAttributedString {
        switch part {
        case .heading(let level, let spans):
            return line(spans, look.heading(level), look, spacing: 4, above: 5)
        case .paragraph(let spans):
            return line(spans, look.body, look, spacing: next?.isItem == true ? 8 : gap)
        case .item(let level, let mark, let spans):
            return item(level, mark, spans, look, spacing: next?.isItem == true ? 5 : gap)
        case .quote(let spans):
            let block = NSTextBlock()
            block.setContentWidth(100, type: .percentageValueType)
            block.setWidth(2, type: .absoluteValueType, for: .border, edge: .minX)
            block.setBorderColor(look.line.nsColor)
            block.setWidth(10, type: .absoluteValueType, for: .padding, edge: .minX)
            block.setWidth(gap, type: .absoluteValueType, for: .margin, edge: .maxY)
            return line(spans, look.body, look, ink: look.faded, spacing: 0, blocks: [block])
        case .code(let code):
            let block = RoundedBlock((isSaid ? look.saidCodeBack : look.codeBack).nsColor)
            block.setContentWidth(100, type: .percentageValueType)
            block.setWidth(10, type: .absoluteValueType, for: .padding)
            block.setWidth(gap, type: .absoluteValueType, for: .margin, edge: .maxY)
            return line([.init(text: code.isEmpty ? " " : code.replacingOccurrences(of: "\n", with: "\u{2028}"))], look.code, look, spacing: 0, blocks: [block], lineBreak: .byCharWrapping)
        case .equation(let latex):
            return equation(latex, look)
        case .table(let header, let rows):
            return table(header, rows, look)
        case .rule:
            let block = NSTextBlock()
            block.setContentWidth(100, type: .percentageValueType)
            block.setWidth(1, type: .absoluteValueType, for: .border, edge: .minY)
            block.setBorderColor(look.line.nsColor)
            block.setWidth(6, type: .absoluteValueType, for: .margin, edge: .minY)
            return line([.init(text: " ")], TextStyle(face: .sans, size: 4, weight: .regular, lineHeight: 6), look, spacing: 0, blocks: [block])
        }
    }

    private static func paragraph(_ style: TextStyle, spacing: CGFloat, above: CGFloat = 0, blocks: [NSTextBlock] = [], lineBreak: NSLineBreakMode = .byWordWrapping) -> NSMutableParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = style.extraLeading
        paragraph.paragraphSpacing = spacing
        paragraph.paragraphSpacingBefore = above
        paragraph.textBlocks = blocks
        paragraph.lineBreakMode = lineBreak
        return paragraph
    }

    private static func line(
        _ spans: [ChatMarkdown.Span], _ style: TextStyle, _ look: ChatLook, ink: RGB? = nil, spacing: CGFloat, above: CGFloat = 0,
        blocks: [NSTextBlock] = [], lineBreak: NSLineBreakMode = .byWordWrapping
    ) -> NSAttributedString {
        let text = NSMutableAttributedString(attributedString: words(spans, style, look, ink: ink))
        text.append(NSAttributedString(string: "\n", attributes: [.font: style.nsFont]))
        text.addAttribute(.paragraphStyle, value: paragraph(style, spacing: spacing, above: above, blocks: blocks, lineBreak: lineBreak), range: NSRange(location: 0, length: text.length))
        return text
    }

    private static func item(_ level: Int, _ mark: String?, _ spans: [ChatMarkdown.Span], _ look: ChatLook, spacing: CGFloat) -> NSAttributedString {
        let text = NSMutableAttributedString(string: "\(mark ?? (level % 2 == 0 ? "•" : "◦"))\t", attributes: [.font: look.body.nsFont, .foregroundColor: look.ink.nsColor])
        text.append(words(spans, look.body, look))
        text.append(NSAttributedString(string: "\n", attributes: [.font: look.body.nsFont]))
        let style = paragraph(look.body, spacing: spacing), start = CGFloat(level) * 18, indent = start + (mark == nil ? 16 : 23 + CGFloat(max(0, (mark?.count ?? 0) - 2)) * 9)
        style.firstLineHeadIndent = start
        style.headIndent = indent
        style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        return text
    }

    private static func equation(_ latex: String, _ look: ChatLook) -> NSAttributedString {
        guard let art = EquationArt.drawn(latex, size: look.equationSize, ink: look.ink, isInline: false) else {
            // Shown as it's written, for as long as it's only half there or if it can't be drawn.
            return set(.code(latex), look, before: nil)
        }
        let text = NSMutableAttributedString(attributedString: attachment(art, latex, side: 0))
        text.append(NSAttributedString(string: "\n"))
        let style = paragraph(look.body, spacing: gap, above: 3)
        style.alignment = .center
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        return text
    }

    private static func table(_ header: [[ChatMarkdown.Span]], _ rows: [[[ChatMarkdown.Span]]], _ look: ChatLook) -> NSAttributedString {
        let result = NSMutableAttributedString(), table = NSTextTable(), style = look.small
        table.numberOfColumns = max(1, header.count)
        // Collapsed ones lie half outside the table, where the right one is cut off. So each line belongs to one cell.
        table.collapsesBorders = false
        table.hidesEmptyCells = false
        for (index, row) in ([header] + rows).enumerated() {
            for (column, spans) in row.enumerated() {
                let cell = NSTextTableBlock(table: table, startingRow: index, rowSpan: 1, startingColumn: column, columnSpan: 1)
                cell.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxX)
                cell.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY)
                if column == 0 { cell.setWidth(1, type: .absoluteValueType, for: .border, edge: .minX) }
                if index == 0 { cell.setWidth(1, type: .absoluteValueType, for: .border, edge: .minY) }
                cell.setBorderColor(look.line.nsColor)
                cell.setWidth(6, type: .absoluteValueType, for: .padding)
                if index == 0 { cell.backgroundColor = look.codeBack.nsColor }
                let said = index == 0 ? spans.map { span in var span = span; span.isBold = true; return span } : spans
                result.append(line(said, style, look, spacing: 0, blocks: [cell]))
            }
        }
        // Keeps what follows from being taken into the last cell.
        result.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 4), .paragraphStyle: paragraph(style, spacing: 0)]))
        return result
    }

    // MARK: Words

    private static func words(_ spans: [ChatMarkdown.Span], _ style: TextStyle, _ look: ChatLook, ink: RGB? = nil) -> NSAttributedString {
        let result = NSMutableAttributedString(), ink = ink ?? look.ink
        for span in spans {
            var style = style
            if span.isBold { style.weight = .bold }
            style.isItalic = span.isItalic
            var attributes: [NSAttributedString.Key: Any] = [.font: style.nsFont, .foregroundColor: ink.nsColor]
            switch span.kind {
            case .text:
                break
            case .code:
                style.face = .mono
                style.size = (style.size * 0.88).rounded()
                style.isItalic = false
                attributes[.font] = style.nsFont
                attributes[pill] = look.ink.nsColor.withAlphaComponent(0.08)
                let end = pillEnd(attributes)
                result.append(end)
                // A short one stays on one line, in one pill.
                let code = span.text.replacingOccurrences(of: "\n", with: " ")
                result.append(NSAttributedString(string: code.count <= longestUnbroken ? code.replacingOccurrences(of: " ", with: "\u{A0}") : code, attributes: attributes))
                result.append(end)
                continue
            case .link(let url):
                attributes[.link] = url
                attributes[.foregroundColor] = look.link.nsColor
            case .equation:
                let size = style.size * 1.12
                let art = EquationArt.drawn(span.text, size: size, ink: ink, isInline: true) ?? .source(span.text, size: size, ink: look.faded)
                result.append(attachment(art, span.text, side: 1.5))
                continue
            }
            // Within a paragraph, a new line is only that.
            result.append(NSAttributedString(string: span.text.replacingOccurrences(of: "\n", with: "\u{2028}"), attributes: attributes))
        }
        return result
    }

    /// A space that no line breaks at, as wide as the room at the end of a pill. So the pill keeps clear of the words
    /// around it, and starts where the line does.
    private static func pillEnd(_ attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let space = "\u{A0}"
        var attributes = attributes
        attributes[.kern] = pillRoom - (space as NSString).size(withAttributes: attributes).width
        attributes[pillEnd] = true
        return NSAttributedString(string: space, attributes: attributes)
    }

    private static func attachment(_ art: EquationArt, _ source: String, side: CGFloat) -> NSAttributedString {
        // Letters can reach a little out of their own space.
        let room: CGFloat = 1, size = CGSize(width: ceil(art.width + 2 * side), height: ceil(art.height + 2 * room))
        let image = NSImage(size: size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            art.draw(at: CGPoint(x: side, y: art.ascent + room), in: context)
            return true
        }
        image.cacheMode = .never
        image.accessibilityDescription = "equation, \(Latex.spoken(source))"
        let attachment = EquationAttachment()
        attachment.image = image
        attachment.bounds = CGRect(x: 0, y: -(art.descent + room), width: size.width, height: size.height)
        let text = NSMutableAttributedString(attachment: attachment)
        text.addAttribute(latex, value: source, range: NSRange(location: 0, length: text.length))
        return text
    }

    /// A stretch of an answer as plain text, with its equations as LaTeX.
    static func plain(_ text: NSAttributedString) -> String {
        var result = ""
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            guard attributes[pillEnd] == nil else { return }
            result += (attributes[latex] as? String).map { "$\($0)$" } ?? text.attributedSubstring(from: range).string.replacingOccurrences(of: "\u{A0}", with: " ")
        }
        return result.replacingOccurrences(of: "\u{2028}", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension ChatMarkdown.Part {
    var isItem: Bool { if case .item = self { true } else { false } }
    /// Drawn in a box, which needs its last line's break.
    var isBoxed: Bool {
        switch self {
        case .code, .table, .quote, .rule: true
        default: false
        }
    }
}

/// One that's wider than the panel is made to fit.
private final class EquationAttachment: NSTextAttachment {
    override func attachmentBounds(for textContainer: NSTextContainer?, proposedLineFragment line: CGRect, glyphPosition position: CGPoint, characterIndex: Int) -> CGRect {
        guard line.width > 1, bounds.width > line.width else { return bounds }
        let scale = line.width / bounds.width
        return CGRect(x: 0, y: bounds.minY * scale, width: bounds.width * scale, height: bounds.height * scale)
    }
}

/// The box behind code.
private final class RoundedBlock: NSTextBlock {
    private let fill: NSColor

    init(_ fill: NSColor) {
        self.fill = fill
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func drawBackground(withFrame frame: NSRect, in view: NSView?, characterRange: NSRange, layoutManager: NSLayoutManager) {
        fill.setFill()
        let margin = width(for: .margin, edge: .maxY)
        NSBezierPath(roundedRect: CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: max(0, frame.height - margin)), xRadius: 8, yRadius: 8).fill()
    }
}

/// Draws the pills behind code in a line. The system's own background is a box as high as the line.
private final class PillLayoutManager: NSLayoutManager {
    var hop: LetterHop?
    /// What brings out the first line.
    var paint: PaintSpread?
    /// The time it's drawn for.
    var now = 0.0
    /// The colour of the letter that's being drawn, if it has one of its own.
    private var tint: CGColor?

    /// The first line, whose letters come out one by one.
    var firstLine: NSRange {
        var line = NSRange()
        if numberOfGlyphs > 0 { _ = lineFragmentRect(forGlyphAt: 0, effectiveRange: &line) }
        return line
    }

    /// The letters that are drawn one by one: those in the air, and those of a line that's still coming out.
    private var apart: IndexSet {
        var apart = IndexSet()
        if let hop, let textStorage, let moving = hop.moving(at: now, letters: textStorage.length), let glyphs = Range(glyphRange(forCharacterRange: NSRange(moving), actualCharacterRange: nil)) {
            apart.insert(integersIn: glyphs)
        }
        if let paint, !paint.isOver(at: now), let line = Range(firstLine) { apart.insert(integersIn: line) }
        return apart
    }

    /// Leaves out the letters that are drawn one by one, as the text view cuts off what's drawn here where its text ends.
    override func drawGlyphs(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
        let apart = apart
        guard !apart.isEmpty, let all = Range(glyphs), let context = NSGraphicsContext.current?.cgContext else { return super.drawGlyphs(forGlyphRange: glyphs, at: origin) }
        context.saveGState()
        if let paint, !paint.isOver(at: now) { context.setAlpha(paint.others(at: now)) }
        for still in IndexSet(integersIn: all).subtracting(apart).rangeView { super.drawGlyphs(forGlyphRange: NSRange(still), at: origin) }
        context.restoreGState()
    }

    func drawApart(at origin: CGPoint) {
        guard let textStorage, let context = NSGraphicsContext.current?.cgContext else { return }
        let line = paint.flatMap { $0.isOver(at: now) ? nil : firstLine }
        for glyph in apart where glyph < numberOfGlyphs {
            let letter = characterIndexForGlyph(at: glyph), pose = hop?.pose(of: letter, at: now) ?? LetterHop.Pose(), one = NSRange(location: glyph, length: 1)
            guard let container = textContainer(forGlyphAt: glyph, effectiveRange: nil) else { continue }
            let fragment = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil), place = location(forGlyphAt: glyph), middle = boundingRect(forGlyphRange: one, in: container).midX
            var drop: CGFloat = 0
            context.saveGState()
            defer { context.restoreGState() }
            var color = textStorage.attribute(.foregroundColor, at: letter, effectiveRange: nil) as? NSColor
            if let line, let paint, NSLocationInRange(glyph, line) {
                let look = paint.letter(at: middle, now: now)
                guard look.opacity > 0 else { continue }
                context.setAlpha(look.opacity)
                drop = look.y
                if let shade = paint.color(at: middle) { color = color?.blended(withFraction: look.tint, of: shade) }
            }
            // It turns and stretches around the middle of its foot.
            let foot = CGPoint(x: origin.x + middle, y: origin.y + fragment.minY + place.y)
            context.translateBy(x: foot.x, y: foot.y + pose.y + drop)
            context.rotate(by: pose.angle)
            context.scaleBy(x: pose.width, y: pose.height)
            context.translateBy(x: -foot.x, y: -foot.y)
            if let air = hop?.color(of: letter) { color = color?.blended(withFraction: pose.tint, of: air) }
            tint = color?.cgColor
            super.drawGlyphs(forGlyphRange: one, at: origin)
            tint = nil
        }
    }

    override func showCGGlyphs(
        _ glyphs: UnsafePointer<CGGlyph>, positions: UnsafePointer<CGPoint>, count: Int, font: NSFont, textMatrix: CGAffineTransform,
        attributes: [NSAttributedString.Key: Any] = [:], in context: CGContext
    ) {
        if let tint { context.setFillColor(tint) }
        super.showCGGlyphs(glyphs, positions: positions, count: count, font: font, textMatrix: textMatrix, attributes: attributes, in: context)
    }

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphs, at: origin)
        guard let textStorage else { return }
        textStorage.enumerateAttribute(ChatTypeset.pill, in: characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)) { color, characters, _ in
            guard let color = color as? NSColor, let font = textStorage.attribute(.font, at: characters.location, effectiveRange: nil) as? NSFont else { return }
            let glyphs = glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
            enumerateLineFragments(forGlyphRange: glyphs) { line, _, container, lineGlyphs, _ in
                let part = NSIntersectionRange(glyphs, lineGlyphs)
                guard part.length > 0 else { return }
                let box = self.boundingRect(forGlyphRange: part, in: container), baseline = line.minY + self.location(forGlyphAt: part.location).y
                let pill = CGRect(x: box.minX, y: baseline - font.ascender - 1, width: box.width, height: font.ascender - font.descender + 2)
                var opacity: CGFloat = 1
                // It comes with what's in it.
                if let paint = self.paint, !paint.isOver(at: self.now) {
                    opacity = NSLocationInRange(part.location, self.firstLine) ? paint.letter(at: box.midX, now: self.now).opacity : paint.others(at: self.now)
                }
                color.withAlphaComponent(color.alphaComponent * opacity).setFill()
                NSBezierPath(roundedRect: pill.offsetBy(dx: origin.x, dy: origin.y), xRadius: 5, yRadius: 5).fill()
            }
        }
    }
}

// MARK: - On screen

/// An answer that can be selected, copied and quoted, but not changed, or what the learner said.
struct ChatText: NSViewRepresentable {
    let markdown: String
    let look: ChatLook
    var hasLinks = true
    /// Whether the learner wrote it. Then only code and equations are drawn, and it's no wider than it has to be.
    var isSaid = false
    /// Set on the answer to something the learner got right. It then takes `LetterHop.room` more above and below.
    var hop: LetterHop?
    /// Set while what was drawn as the tutor was thinking turns into it.
    var paint: PaintSpread?
    /// Called with what's selected, or `nil` once nothing is.
    var onSelect: (String?) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ChatTextView {
        let view = isSaid ? SaidView() : AnswerView()
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: ChatTextView, context: Context) {
        context.coordinator.onSelect = onSelect
        view.show(markdown, look, hasLinks: hasLinks)
        view.hop = hop
        view.paint = paint
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: ChatTextView, context: Context) -> CGSize? {
        let width = proposal.width.map { $0.isFinite ? max(40, $0) : 380 } ?? 380
        let fitted = isSaid ? view.fittingWidth(in: width) : width
        return CGSize(width: fitted, height: view.height(for: fitted))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onSelect: (String?) -> Void = { _ in }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? ChatTextView else { return }
            onSelect(view.selectedText)
        }
    }

    final class AnswerView: ChatTextView {}

    final class SaidView: ChatTextView {
        override var isSaid: Bool { true }
    }

    class ChatTextView: NSTextView {
        var isSaid: Bool { false }
        private var shown: (markdown: String, look: ChatLook)?
        private var known: (width: CGFloat, height: CGFloat)?
        /// The view doesn't hold on to it by itself.
        private var ownStorage: NSTextStorage?
        private var link: CADisplayLink?
        private var isBeingWritten = false
        /// Where letters were in the air.
        private var stirred = CGRect.null

        var hop: LetterHop? {
            didSet {
                guard hop !== oldValue else { return }
                (layoutManager as? PillLayoutManager)?.hop = hop
                textContainerInset = CGSize(width: 0, height: hop == nil ? 0 : LetterHop.room)
                known = nil
                needsDisplay = true
                startHopping()
            }
        }

        var paint: PaintSpread? {
            didSet {
                guard paint !== oldValue else { return }
                (layoutManager as? PillLayoutManager)?.paint = paint
                needsDisplay = true
                startHopping()
            }
        }

        /// Whether any of its letters have yet to hop or dry.
        private func isMoving(at now: Double) -> Bool {
            if let paint, !paint.isOver(at: now) { return true }
            guard let hop, let textStorage else { return false }
            return !hop.isOver(at: now, letters: textStorage.length)
        }

        private func startHopping() {
            guard link == nil, window != nil, isMoving(at: CACurrentMediaTime()) else { return }
            // The first picture of it has to be right too.
            takeStep(CACurrentMediaTime())
            link = displayLink(target: self, selector: #selector(stepHop))
            link?.add(to: .main, forMode: .common)
        }

        private func stopHopping() {
            link?.invalidate()
            link = nil
        }

        @objc private func stepHop() {
            let now = CACurrentMediaTime()
            takeStep(now)
            if !isMoving(at: now) { stopHopping() }
        }

        private func takeStep(_ now: Double) {
            guard let textStorage, let layout = layoutManager as? PillLayoutManager, let textContainer else { return }
            let letters = textStorage.length
            layout.now = now
            if let paint {
                // Once more after it's over, to leave it as it was.
                needsDisplay = true
                let line = layout.firstLine
                if line.length > 0, !paint.isOver(at: now) {
                    // Its only line may still get longer while it's being written.
                    let isGrowing = isBeingWritten && NSMaxRange(line) >= layout.numberOfGlyphs
                    paint.follow(layout.lineFragmentUsedRect(forGlyphAt: 0, effectiveRange: nil), room: isGrowing ? textContainer.size.width : nil, at: now)
                }
            }
            guard let hop, paint?.isReadyToHop(at: now) ?? true else { return }
            hop.advance(to: now, letters: letters)
            var moved = CGRect.null
            if let moving = hop.moving(at: now, letters: letters) {
                let box = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: NSRange(moving), actualCharacterRange: nil), in: textContainer)
                moved = CGRect(x: 0, y: box.minY, width: bounds.width, height: box.height).insetBy(dx: 0, dy: -LetterHop.room).offsetBy(dx: 0, dy: textContainerInset.height)
            }
            let changed = stirred.union(moved)
            if !changed.isNull { setNeedsDisplay(changed) }
            stirred = moved
        }

        override func draw(_ dirtyRect: NSRect) {
            // It leaves the context cut down to its text, and letters hop out of that.
            NSGraphicsContext.saveGraphicsState()
            super.draw(dirtyRect)
            NSGraphicsContext.restoreGraphicsState()
            (layoutManager as? PillLayoutManager)?.drawApart(at: textContainerOrigin)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { stopHopping() } else { startHopping() }
        }

        init() {
            // The first text system, as only it has tables.
            let storage = NSTextStorage(), layout = PillLayoutManager(), container = NSTextContainer(size: CGSize(width: 380, height: CGFloat.greatestFiniteMagnitude))
            storage.addLayoutManager(layout)
            layout.addTextContainer(container)
            container.lineFragmentPadding = 0
            container.widthTracksTextView = true
            super.init(frame: .zero, textContainer: container)
            ownStorage = storage
            isEditable = false
            isSelectable = true
            drawsBackground = false
            textContainerInset = .zero
            isVerticallyResizable = false
            isAutomaticLinkDetectionEnabled = false
        }

        override init(frame: NSRect, textContainer: NSTextContainer?) { super.init(frame: frame, textContainer: textContainer) }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        func show(_ markdown: String, _ look: ChatLook, hasLinks: Bool = true) {
            guard shown?.markdown != markdown || shown?.look != look else { return }
            shown = (markdown, look)
            isBeingWritten = !hasLinks
            known = nil
            linkTextAttributes = [.foregroundColor: look.link.nsColor, .underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
            selectedTextAttributes = [.backgroundColor: look.ink.nsColor.withAlphaComponent(0.2)]
            textStorage?.setAttributedString(ChatTypeset.text(markdown, look, hasLinks: hasLinks, isSaid: isSaid))
            startHopping()
            setAccessibilityLabel(isSaid ? "You: \(markdown)" : "Tutor's answer")
        }

        func height(for width: CGFloat) -> CGFloat {
            if let known, known.width == width { return known.height }
            guard let layoutManager, let textContainer else { return 0 }
            if textContainer.size.width != width { textContainer.size = CGSize(width: width, height: .greatestFiniteMagnitude) }
            layoutManager.ensureLayout(for: textContainer)
            let height = ceil(layoutManager.usedRect(for: textContainer).height) + 2 * textContainerInset.height
            known = (width, height)
            return height
        }

        /// As wide as its longest line, or as wide as it may be with a box in it.
        func fittingWidth(in width: CGFloat) -> CGFloat {
            guard let layoutManager, let textContainer, let textStorage else { return width }
            var hasBox = false
            textStorage.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: textStorage.length)) { style, _, _ in
                if (style as? NSParagraphStyle)?.textBlocks.isEmpty == false { hasBox = true }
            }
            guard !hasBox else { return width }
            known = nil
            textContainer.size = CGSize(width: width, height: .greatestFiniteMagnitude)
            layoutManager.ensureLayout(for: textContainer)
            // A little more than it takes, so that no word is moved to the next line by rounding.
            var widest: CGFloat = 0
            layoutManager.enumerateLineFragments(forGlyphRange: layoutManager.glyphRange(for: textContainer)) { _, used, _, _, _ in widest = max(widest, used.maxX) }
            return min(width, ceil(widest) + 1)
        }

        var selectedText: String? {
            let range = selectedRange()
            guard range.length > 0, let textStorage, NSMaxRange(range) <= textStorage.length else { return nil }
            let text = ChatTypeset.plain(textStorage.attributedSubstring(from: range))
            return text.isEmpty ? nil : text
        }

        override func copy(_ sender: Any?) {
            guard let selectedText else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(selectedText, forType: .string)
        }

        // The list it's in scrolls, not this.
        override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
    }
}
