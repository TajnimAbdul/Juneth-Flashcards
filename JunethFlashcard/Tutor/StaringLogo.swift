import AppKit
import SwiftUI

nonisolated extension LogoPicture {
    /// The most that an eye moves, in widths of the logo.
    private static let reach: CGFloat = 0.1
    /// How much of that is left for looking down, as they'd sink into the letters.
    private static let down: CGFloat = 0.3

    /// How far each dot leans towards the pointer, as if they were eyes. Each looks from where it is itself, so they turn inwards
    /// for what's between them.
    /// - Parameter pointer: In widths of the logo, from its middle.
    static func gaze(at pointer: CGPoint) -> [CGVector] {
        resting.dots.map { dot in
            let x = pointer.x - dot.center.x, y = pointer.y - dot.center.y, distance = hypot(x, y)
            guard distance > 0.0001 else { return .zero }
            let lean = reach * tanh(distance / 0.35) / distance
            return CGVector(dx: x * lean, dy: y * lean * (y > 0 ? down : 1))
        }
    }

    /// The logo at rest, but for its eyes.
    static func staring(_ gaze: [CGVector]) -> LogoPicture { resting.looking(gaze) }

    /// A moment of a move, which the eyes turn away from the pointer for and come back to it after.
    static func making(_ move: LogoMove, at time: Double, looking gaze: [CGVector]) -> LogoPicture {
        let turn = 0.25, left = min(time, move.duration - time)
        return making(move, at: time).looking(gaze, by: 1 - ease(left, turn))
    }

    /// - Parameter part: How much of the way the eyes go, from 0 to 1.
    private func looking(_ gaze: [CGVector], by part: Double = 1) -> LogoPicture {
        guard part > 0 else { return self }
        var picture = self
        for (index, look) in gaze.enumerated() where picture.dots.indices.contains(index) {
            picture.dots[index].center.x += look.dx * part
            picture.dots[index].center.y += look.dy * part
        }
        picture.keepDotsOffLine()
        return picture
    }

    /// The part of the line that's there as one smooth curve. Drawn as large as this, its many short pieces show cracks where it
    /// turns.
    var curve: Path {
        // Less would only be a sliver.
        guard shown.upperBound - shown.lowerBound > 0.01 else { return Path() }
        let points = stride(from: 0, to: line.count, by: 4).map { line[$0] }
        let whole = Path { path in
            path.move(to: line[0])
            for (point, next) in zip(points.dropFirst(), points.dropFirst(2)) {
                path.addQuadCurve(to: CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2), control: point)
            }
            path.addLine(to: line[line.count - 1])
        }
        return shown == 0...1 ? whole : whole.trimmedPath(from: shown.lowerBound, to: shown.upperBound)
    }
}

/// The tutor's logo in an empty chat, large and faint. It makes one of its moves as the chat opens. Otherwise its eyes never leave
/// the pointer, wherever that is on the screen.
struct StaringLogo: NSViewRepresentable {
    let color: RGB
    /// Where the pointer is on the screen. Replaced in tests.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }

    static let width: CGFloat = 96
    /// With room for its moves, which go well outside of it.
    static let size = CGSize(width: 168, height: 168)
    /// What of that is always empty at rest, above and below.
    static let spare: CGFloat = 22

    func makeNSView(context: Context) -> Face { Face() }

    func updateNSView(_ face: Face, context: Context) {
        face.pointer = pointer
        face.width = Self.width
        face.isStill = context.environment.accessibilityReduceMotion
        face.color = color.nsColor
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Face, context: Context) -> CGSize? { Self.size }

    final class Face: Watcher {
        var color = NSColor.clear { didSet { if color != oldValue { needsDisplay = true } } }

        private(set) var playing: (move: LogoMove, start: CFTimeInterval)?
        private var hasPlayed = false
        /// The one before, in whichever chat that was.
        private static var lastMove: LogoMove?
        /// The chat is still coming in until then.
        private static let wait = 0.3

        override func hasLooked() { needsDisplay = true }

        /// It starts with the first frame that's shown, and not with the view, which can be there for a while before.
        override func step(_ now: CFTimeInterval) {
            if !hasPlayed {
                hasPlayed = true
                guard !isStill else { return }
                let move = LogoMove.next(after: Self.lastMove)
                (playing, Self.lastMove) = ((move, now + Self.wait), move)
            }
            guard let playing else { return }
            needsDisplay = true
            if now > playing.start + playing.move.duration { self.playing = nil }
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            let width = StaringLogo.width
            let picture = playing.map { LogoPicture.making($0.move, at: max(0, CACurrentMediaTime() - $0.start), looking: gaze) } ?? .staring(gaze)
            let scale = CGAffineTransform(translationX: bounds.midX, y: bounds.midY).scaledBy(x: width, y: width)
            context.setStrokeColor(color.cgColor)
            context.setFillColor(color.cgColor)
            context.setLineWidth(LogoPicture.lineWidth * width)
            context.setLineJoin(.round)
            context.addPath(picture.curve.applying(scale).cgPath)
            context.strokePath()
            for dot in picture.dots where dot.scale > 0 {
                let size = LogoPicture.dotSize * dot.scale
                context.fillEllipse(in: CGRect(x: dot.center.x - size / 2, y: dot.center.y - size / 2, width: size, height: size).applying(scale))
            }
        }
    }
}

/// Behind a logo that's drawn by SwiftUI, in the same place, to say where its eyes look.
struct EyeTracker: NSViewRepresentable {
    /// Of the logo.
    let width: CGFloat
    let pointer: () -> CGPoint
    let look: ([CGVector]) -> Void

    func makeNSView(context: Context) -> View { View() }

    func updateNSView(_ view: View, context: Context) {
        (view.width, view.pointer, view.look) = (width, pointer, look)
        view.isStill = context.environment.accessibilityReduceMotion
    }

    final class View: Watcher {
        var look: ([CGVector]) -> Void = { _ in }

        override func hasLooked() { look(gaze) }
    }
}

/// Keeps the eyes of a logo in its middle on the pointer. It asks where that is for each frame, as a view is only told of moves
/// over itself.
class Watcher: NSView {
    var pointer: () -> CGPoint = { .zero }
    /// Of the logo.
    var width: CGFloat = 1
    /// Has the eyes look ahead.
    var isStill = false

    private(set) var gaze = [CGVector](repeating: .zero, count: LogoPicture.resting.dots.count)
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    /// How fast they catch up with the pointer.
    private static let speed = 16.0

    /// Called for each frame.
    func step(_ now: CFTimeInterval) {}

    /// Called only if the eyes have moved.
    func hasLooked() {}

    override var isFlipped: Bool { true }
    /// Clicks and drags go to what's behind it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        (link, last) = (nil, nil)
        guard window != nil else { return }
        link = displayLink(target: self, selector: #selector(follow))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func follow() {
        guard let window else { return }
        let now = CACurrentMediaTime(), passed = min(0.1, now - (last ?? now))
        last = now
        step(now)
        let place = convert(window.convertPoint(fromScreen: pointer()), from: nil)
        let wanted = isStill ? gaze.map { _ in .zero } : LogoPicture.gaze(at: CGPoint(x: (place.x - bounds.midX) / width, y: (place.y - bounds.midY) / width))
        let part = 1 - exp(-Self.speed * passed)
        let next = zip(gaze, wanted).map { CGVector(dx: $0.dx + ($1.dx - $0.dx) * part, dy: $0.dy + ($1.dy - $0.dy) * part) }
        // Less than that can't be seen.
        guard zip(gaze, next).contains(where: { hypot($1.dx - $0.dx, $1.dy - $0.dy) > 0.0002 }) else { return }
        gaze = next
        hasLooked()
    }
}
