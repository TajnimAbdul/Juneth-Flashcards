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
    private var lift: CGFloat {
        let font = style.nsFont
        return ((style.lineHeight - (font.ascender - font.descender)) / 2).rounded()
    }

    /// Where letters stand, from the top of their line.
    var baseline: CGFloat { style.lineHeight + style.nsFont.descender.rounded() - lift }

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
        var font = words.nsFont
        if styles.contains(.italic) {
            font = Self.italic(font)
        }
        attributes[.font] = font
        return attributes
    }

    /// The bundled fonts have no italics, so theirs are slanted.
    private static func italic(_ font: NSFont) -> NSFont {
        let italic = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        if italic.fontDescriptor.symbolicTraits.contains(.italic) { return italic }
        var slant = CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)
        return CTFontCreateCopyWithAttributes(font, font.pointSize, &slant, nil)
    }

    func string(_ text: RichText) -> NSAttributedString {
        let string = NSMutableAttributedString()
        for (index, run) in text.runs.enumerated() {
            let part = NSMutableAttributedString(string: run.text, attributes: attributes(run.styles))
            let isCode = run.styles.contains(.code)
            if index + 1 < text.runs.count, isCode != text.runs[index + 1].styles.contains(.code) {
                let last = (run.text as NSString).rangeOfComposedCharacterSequence(at: run.text.utf16.count - 1)
                part.removeAttribute(.tracking, range: last)
                part.addAttribute(.kern, value: Self.codeSpace, range: last)
            }
            string.append(part)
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
}

extension NSAttributedString {
    /// The text with only the styles the learner can choose.
    var richText: RichText {
        var runs: [RichText.Run] = []
        enumerateAttribute(.inlineStyles, in: NSRange(location: 0, length: length)) { value, range, _ in
            runs.append(.init(text: attributedSubstring(from: range).string, styles: InlineStyles(rawValue: value as? Int ?? 0)))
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

/// Draws letters in the middle of their line, and pills behind inline code.
private final class PillFragment: NSTextLayoutFragment {
    /// How far the pill reaches past its text at the sides.
    private static let outset: CGFloat = 3

    override var renderingSurfaceBounds: CGRect { super.renderingSurfaceBounds.insetBy(dx: -6, dy: -12) }

    override func draw(at point: CGPoint, in context: CGContext) {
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
        // Counted, as an empty last line isn't always part of the layout.
        var lines = 0
        manager.enumerateTextLayoutFragments(from: nil) { fragment in
            lines += fragment.textLineFragments.count { $0.characterRange.length > 0 }
            return true
        }
        if key.text.isEmpty || key.text.string.hasSuffix("\n") { lines += 1 }
        size = CGSize(
            width: ceil(manager.usageBoundsForTextContainer.width),
            height: CGFloat(lines) * key.look.style.lineHeight
        )
    }

    func draw(at origin: CGPoint, in context: CGContext) {
        manager.enumerateTextLayoutFragments(from: nil) { fragment in
            let frame = fragment.layoutFragmentFrame
            fragment.draw(at: CGPoint(x: origin.x + frame.minX, y: origin.y + frame.minY), in: context)
            return true
        }
    }
}
