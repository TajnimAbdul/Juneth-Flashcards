import AppKit

/// How a block's text is set. The editor and the finished card both go by this, so they match exactly.
struct TextLook: Hashable {
    let style: TextStyle
    let ink: RGB
    /// The colour behind inline code.
    let pill: RGB
    /// Behind words marked as new or changed.
    let wash: RGB
    /// The colour of words marked as taken out.
    let faded: RGB
    var wraps = true

    private static let codeScale: CGFloat = 0.88
    /// The room between inline code and the words around it, some of which its pill takes up.
    private static let codeSpace: CGFloat = 4

    /// A line's extra height all goes above its letters. Raising them this much puts half of it below.
    var lift: CGFloat {
        let font = style.nsFont
        return ((style.lineHeight - (font.ascender - font.descender)) / 2).rounded()
    }

    /// Where letters stand, from the top of their line.
    var baseline: CGFloat { style.lineHeight + style.nsFont.descender.rounded() - lift }

    /// How large equations are set in the text.
    var equationSize: CGFloat { Self.equationSize(style) }

    /// The maths font has small letters, so it's set a little larger than the words around it.
    static func equationSize(_ style: TextStyle) -> CGFloat { style.size * 1.12 }

    func attributes(_ styles: InlineStyles) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = style.lineHeight
        paragraph.maximumLineHeight = style.lineHeight
        if !wraps { paragraph.lineBreakMode = .byClipping }
        var attributes: [NSAttributedString.Key: Any] = [
            .inlineStyles: styles.rawValue,
            .foregroundColor: ink.nsColor,
            .paragraphStyle: paragraph,
            .lift: lift
        ]
        var words = style
        if styles.contains(.bold) { words.weight = .bold }
        if styles.contains(.code) {
            words.face = .mono
            words.size = (style.size * Self.codeScale).rounded()
            attributes[.pill] = pill.nsColor
        } else {
            attributes[.tracking] = style.tracking
        }
        if styles.contains(.washed) { attributes[.wash] = wash.nsColor }
        if styles.contains(.underlined) { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if styles.contains(.removed) {
            attributes[.foregroundColor] = faded.nsColor
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        words.isItalic = styles.contains(.italic)
        attributes[.font] = words.nsFont
        return attributes
    }

    func string(_ text: RichText) -> NSAttributedString {
        let string = NSMutableAttributedString()
        var isTall = false
        for (index, run) in text.runs.enumerated() {
            let part: NSMutableAttributedString
            if run.isEquation {
                let equation = InlineEquation(run.text, self, ink: run.styles.contains(.removed) ? faded : ink)
                isTall = isTall || equation.isTall
                // Has the styles of the words before it, as what's typed after it takes them on.
                let before = text.runs[..<index].last { !$0.isEquation }?.styles.subtracting(.code) ?? []
                part = NSMutableAttributedString(string: RichText.equationMark, attributes: attributes(before.union(run.styles.subtracting(.equation))))
                part.addAttribute(.attachment, value: equation, range: NSRange(location: 0, length: part.length))
            } else {
                part = NSMutableAttributedString(string: run.text, attributes: attributes(run.styles))
            }
            let isCode = run.styles.contains(.code)
            if index + 1 < text.runs.count, isCode != text.runs[index + 1].styles.contains(.code) {
                let last = (part.string as NSString).rangeOfComposedCharacterSequence(at: part.length - 1)
                part.removeAttribute(.tracking, range: last)
                part.addAttribute(.kern, value: Self.codeSpace, range: last)
            }
            string.append(part)
        }
        if isTall {
            // Lets the lines with tall equations grow.
            let paragraph = NSMutableParagraphStyle()
            paragraph.minimumLineHeight = style.lineHeight
            string.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: string.length))
        }
        return string
    }
}

extension NSAttributedString.Key {
    /// The raw value of a letter's `InlineStyles`.
    static let inlineStyles = NSAttributedString.Key("JunethInlineStyles")
    /// How far a line's letters are raised as they're drawn. The system's own baseline offset would shrink the line.
    static let lift = NSAttributedString.Key("JunethLift")
    /// The colour of the pill drawn behind inline code.
    static let pill = NSAttributedString.Key("JunethPill")
    /// The colour drawn behind words that were added or changed.
    static let wash = NSAttributedString.Key("JunethWash")
    /// The colour of a box behind a whole paragraph, as wide as the page. Only the tutor's box to write in has them, as
    /// code on a card is a view of its own.
    static let box = NSAttributedString.Key("JunethBox")
}

extension NSAttributedString {
    /// The text with only the styles the learner can choose.
    var richText: RichText {
        var runs: [RichText.Run] = []
        enumerateAttributes(in: NSRange(location: 0, length: length)) { attributes, range, _ in
            let text = (string as NSString).substring(with: range)
            if let equation = attributes[.attachment] as? InlineEquation, text == RichText.equationMark {
                runs.append(.equation(equation.latex))
            } else {
                runs.append(.init(text: text, styles: InlineStyles(rawValue: attributes[.inlineStyles] as? Int ?? 0)))
            }
        }
        return RichText(runs: runs)
    }

    /// Whether any of it came from outside, such as from dictation, and isn't set as the block is.
    var hasForeignText: Bool {
        var found = false
        enumerateAttribute(.inlineStyles, in: NSRange(location: 0, length: length)) { value, _, stop in
            if value == nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }
}

/// Draws letters in the middle of their line, pills behind inline code, and equations.
private final class PillFragment: NSTextLayoutFragment {
    /// How far the pill reaches past its text at the sides.
    private static let outset: CGFloat = 3

    override var renderingSurfaceBounds: CGRect {
        let bounds = super.renderingSurfaceBounds.insetBy(dx: -6, dy: -12)
        return box == nil ? bounds : bounds.union(boxFrame)
    }

    /// Between a box and what's above and below it, and then the text in it.
    private static let boxGap: CGFloat = 4, boxPadding: CGFloat = 9

    private var box: NSColor? {
        guard let text = (textElement as? NSTextParagraph)?.attributedString, text.length > 0 else { return nil }
        return text.attribute(.box, at: 0, effectiveRange: nil) as? NSColor
    }

    override var topMargin: CGFloat { box == nil ? super.topMargin : Self.boxGap + Self.boxPadding }
    override var bottomMargin: CGFloat { box == nil ? super.bottomMargin : Self.boxGap + Self.boxPadding }

    /// From where the fragment is drawn.
    private var boxFrame: CGRect {
        let frame = layoutFragmentFrame, width = textLayoutManager?.textContainer?.size.width ?? frame.width
        return CGRect(x: -frame.minX, y: Self.boxGap, width: width, height: max(0, frame.height - 2 * Self.boxGap))
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        if let box {
            context.saveGState()
            context.setFillColor(box.cgColor)
            context.addPath(CGPath(roundedRect: boxFrame.offsetBy(dx: point.x, dy: point.y), cornerWidth: 8, cornerHeight: 8, transform: nil))
            context.fillPath()
            context.restoreGState()
        }
        var point = point
        if let text = textLineFragments.first?.attributedString, text.length > 0 {
            point.y -= text.attribute(.lift, at: 0, effectiveRange: nil) as? CGFloat ?? 0
        }
        for line in textLineFragments { drawWash(behind: line, at: point, in: context) }
        for line in textLineFragments {
            line.attributedString.enumerateAttributes(in: line.characterRange) { attributes, range, _ in
                guard let color = attributes[.pill] as? NSColor, let font = attributes[.font] as? NSFont else { return }
                // A place between two letters is reported halfway through any extra space between them.
                let start = line.locationForCharacter(at: range.location).x + Self.space(after: range.location - 1, in: line) / 2
                let end = line.locationForCharacter(at: range.upperBound).x - Self.space(after: range.upperBound - 1, in: line) / 2
                let baseline = point.y + line.typographicBounds.minY + line.glyphOrigin.y
                let pill = CGRect(
                    x: point.x + line.typographicBounds.minX + start - Self.outset,
                    y: baseline - font.ascender - 1,
                    width: end - start + 2 * Self.outset,
                    height: font.ascender - font.descender + 2
                )
                context.saveGState()
                context.setFillColor(color.cgColor)
                context.addPath(CGPath(roundedRect: pill, cornerWidth: 5, cornerHeight: 5, transform: nil))
                context.fillPath()
                context.restoreGState()
            }
        }
        super.draw(at: point, in: context)
        for line in textLineFragments { drawEquations(of: line, at: point, in: context) }
    }

    private func drawEquations(of line: NSTextLineFragment, at point: CGPoint, in context: CGContext) {
        line.attributedString.enumerateAttribute(.attachment, in: line.characterRange) { value, range, _ in
            guard let equation = value as? InlineEquation else { return }
            let start = CGPoint(
                x: point.x + line.typographicBounds.minX + line.locationForCharacter(at: range.location).x + InlineEquation.side,
                y: point.y + line.typographicBounds.minY + line.glyphOrigin.y
            )
            equation.art.draw(at: start, scale: equation.scale(in: textLayoutManager?.textContainer), in: context)
        }
    }

    /// Under everything else, and in one piece behind words that follow each other.
    private func drawWash(behind line: NSTextLineFragment, at point: CGPoint, in context: CGContext) {
        line.attributedString.enumerateAttribute(.wash, in: line.characterRange) { color, range, _ in
            guard let color = color as? NSColor,
                  let font = line.attributedString.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont else { return }
            let start = line.locationForCharacter(at: range.location).x, end = line.locationForCharacter(at: range.upperBound).x
            let baseline = point.y + line.typographicBounds.minY + line.glyphOrigin.y
            context.saveGState()
            context.setFillColor(color.cgColor)
            context.addPath(CGPath(
                roundedRect: CGRect(
                    x: point.x + line.typographicBounds.minX + start - 1, y: baseline - font.ascender - 1,
                    width: max(2, end - start + 2), height: font.ascender - font.descender + 2
                ),
                cornerWidth: 2, cornerHeight: 2, transform: nil
            ))
            context.fillPath()
            context.restoreGState()
        }
    }

    private static func space(after index: Int, in line: NSTextLineFragment) -> CGFloat {
        guard index >= line.characterRange.location else { return 0 }
        return line.attributedString.attribute(.kern, at: index, effectiveRange: nil) as? CGFloat ?? 0
    }
}

final class PillLayout: NSObject, NSTextLayoutManagerDelegate {
    static let shared = PillLayout()

    func textLayoutManager(
        _ manager: NSTextLayoutManager,
        textLayoutFragmentFor location: any NSTextLocation,
        in element: NSTextElement
    ) -> NSTextLayoutFragment {
        PillFragment(textElement: element, range: element.elementRange)
    }

    /// Keeps a comma after an equation, or a bracket before it, on the same line.
    func textLayoutManager(
        _ manager: NSTextLayoutManager, shouldBreakLineBefore location: any NSTextLocation, hyphenating: Bool
    ) -> Bool {
        guard let content = manager.textContentManager as? NSTextContentStorage, let text = content.textStorage?.string as NSString? else { return true }
        let place = content.offset(from: content.documentRange.location, to: location)
        guard place > 0, place < text.length else { return true }
        let units = [text.character(at: place - 1), text.character(at: place)], mark = RichText.equationMark.utf16.first
        return !units.contains { $0 == mark } || units.contains(where: RichText.isSpace)
    }
}

/// A block's text laid out at a width, to be measured and drawn. Uses the same machinery as a text view.
final class Typeset {
    let size: CGSize

    private let storage = NSTextContentStorage()
    private let manager = NSTextLayoutManager()

    private struct Key: Hashable {
        let text: RichText
        let look: TextLook
        let width: CGFloat
    }

    private static var cache: [Key: Typeset] = [:]

    /// - Parameter width: Ignored by text that doesn't wrap.
    static func text(_ text: RichText, _ look: TextLook, width: CGFloat) -> Typeset {
        let key = Key(text: text, look: look, width: look.wraps ? max(1, width) : BlockTextView.unlimited.width)
        if let typeset = cache[key] { return typeset }
        // Every letter typed adds one.
        if cache.count > 400 { cache.removeAll() }
        let typeset = Typeset(key)
        cache[key] = typeset
        return typeset
    }

    private init(_ key: Key) {
        let container = NSTextContainer(size: CGSize(width: key.width, height: 0))
        container.lineFragmentPadding = 0
        manager.delegate = PillLayout.shared
        manager.textContainer = container
        storage.addTextLayoutManager(manager)
        storage.textStorage?.setAttributedString(key.look.string(key.text))
        manager.ensureLayout(for: manager.documentRange)
        // Added up, as an empty last line isn't always part of the layout. Only equations make a line any taller.
        let lineHeight = key.look.style.lineHeight, hasEquation = key.text.hasEquation
        var height: CGFloat = 0
        manager.enumerateTextLayoutFragments(from: nil) { fragment in
            for line in fragment.textLineFragments where line.characterRange.length > 0 {
                height += hasEquation ? max(lineHeight, line.typographicBounds.height) : lineHeight
            }
            return true
        }
        if key.text.isEmpty || key.text.marked.hasSuffix("\n") { height += lineHeight }
        size = CGSize(width: ceil(manager.usageBoundsForTextContainer.width), height: ceil(height))
    }

    func draw(at origin: CGPoint, in context: CGContext) {
        manager.enumerateTextLayoutFragments(from: nil) { fragment in
            let frame = fragment.layoutFragmentFrame
            fragment.draw(at: CGPoint(x: origin.x + frame.minX, y: origin.y + frame.minY), in: context)
            return true
        }
    }
}
