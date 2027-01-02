import AppKit

/// What a card that's thrown at the chat asks, as it's written out in the box.
struct TypedQuestion: Identifiable, Equatable {
    /// Each time is another, also with the same words.
    let id = UUID()
    let text: String
    /// By the clock of the screen.
    let start = CACurrentMediaTime()

    /// A chat that's opened again later just has the words in its box.
    var isFresh: Bool { CACurrentMediaTime() - start < 1 }

    /// When each letter comes, from the first picture on. It waits until the blow has got to the box, and a little at each space.
    static func times(of text: String) -> [Double] {
        var time = 0.1
        return text.utf16.map { unit in
            defer { time += RichText.isSpace(unit) ? 0.075 : 0.045 }
            return time
        }
    }
}

/// Lies over the box while a question is written out, as its letters hop out of it. The words are all in the box from the start,
/// where they can't be seen until this is over.
final class TypedLetters: NSView {
    struct Letter {
        let text: NSAttributedString
        let color: NSColor
    }

    private let letters: [Letter], colors: [NSColor], times: [Double]
    /// Where a letter starts on its line, in this view.
    private let foot: (Int) -> CGPoint?
    /// Called as letters come, with how many there are.
    private let reach: (Int) -> Void
    private let finish: () -> Void
    private var link: CADisplayLink?
    private var start: Double?
    /// The time it's drawn for, from the first picture on.
    var now = 0.0 { didSet { needsDisplay = true } }
    private var reached = 0

    init(_ letters: [Letter], times: [Double], colors: [NSColor], foot: @escaping (Int) -> CGPoint?, reach: @escaping (Int) -> Void, finish: @escaping () -> Void) {
        (self.letters, self.times, self.colors, self.foot, self.reach, self.finish) = (letters, times, colors, foot, reach, finish)
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        link = displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func step() {
        let time = CACurrentMediaTime()
        if start == nil { start = time }
        now = time - (start ?? time)
        let count = times.prefix { $0 <= now }.count
        if count > reached {
            reached = count
            reach(count)
        }
        if now > (times.last ?? 0) + LetterHop.duration { finish() }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        for index in letters.indices where times[index] < now {
            guard let foot = foot(index) else { continue }
            let letter = letters[index], progress = (now - times[index]) / LetterHop.duration
            let pose = LetterHop.pose(at: progress, lean: LetterHop.lean(of: index))
            let color = colors.isEmpty ? letter.color : letter.color.blended(withFraction: pose.tint, of: colors[index % colors.count]) ?? letter.color
            let text = NSMutableAttributedString(attributedString: letter.text)
            text.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: text.length))
            let line = CTLineCreateWithAttributedString(text), half = CTLineGetTypographicBounds(line, nil, nil, nil) / 2
            context.saveGState()
            context.setAlpha(min(1, progress / 0.12))
            // It turns and stretches around the middle of its foot. Letters are drawn upwards, and the view counts down.
            context.translateBy(x: foot.x + half, y: foot.y + pose.y)
            context.rotate(by: pose.angle)
            context.scaleBy(x: pose.width, y: -pose.height)
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: -half, y: 0)
            CTLineDraw(line, context)
            context.restoreGState()
        }
    }
}
