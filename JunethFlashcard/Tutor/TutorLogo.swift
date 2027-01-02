import SwiftUI

/// The moves that the tutor's logo makes under the pointer.
nonisolated enum LogoMove: CaseIterable, Sendable {
    /// The dots whirl around each other, and the line sways round after them.
    case dizzy
    /// The line runs off out of its end, and is written again.
    case organic
    /// The loop is pulled out into a wave, and coils up again.
    case stretchy
    /// It sways from side to side, the top after the foot.
    case wavy
    /// The line is pushed down, and springs up.
    case bouncy

    /// In seconds.
    var duration: Double {
        switch self {
        case .dizzy: 1.8
        case .organic: 1.5
        case .stretchy: 1.6
        case .wavy: 1.5
        case .bouncy: 1.2
        }
    }

    /// Any but the last one, at random.
    static func next(after last: LogoMove?) -> LogoMove { allCases.filter { $0 != last }.randomElement() ?? .dizzy }
}

/// The logo at one moment: a line and two dots. It was drawn by hand, and is as wide as 1 with its middle at zero. The drawing has
/// another, larger loop, which is left out as it was too much for a small button.
nonisolated struct LogoPicture: Equatable {
    struct Dot: Equatable {
        var center: CGPoint
        var scale: CGFloat = 1
    }

    /// Equally far apart along the line, as long as it rests.
    var line: [CGPoint]
    /// The part of the line that's there, from 0 to 1.
    var shown: ClosedRange<CGFloat> = 0...1
    var dots: [Dot]

    static let lineWidth: CGFloat = 46 / width
    static let dotSize: CGFloat = 63.8 / width

    static let resting = LogoPicture(line: restingLine, dots: [600, 446].map { Dot(center: place(CGPoint(x: $0, y: 160))) })

    /// - Parameter time: In seconds, since the move began. It starts and ends at rest.
    static func making(_ move: LogoMove, at time: Double) -> LogoPicture {
        guard time > 0, time < move.duration else { return resting }
        var picture = resting
        switch move {
        case .dizzy: picture.whirl(at: time)
        case .organic: picture.write(at: time)
        case .stretchy: picture.stretch(at: time)
        case .wavy: picture.wave(at: time)
        case .bouncy: picture.bounce(at: time)
        }
        if move != .organic { picture.keepDotsOffLine() }
        return picture
    }

    /// The line that's there, or `nil` if there's none.
    var path: Path? {
        let last = CGFloat(line.count - 1), from = shown.lowerBound * last, to = shown.upperBound * last
        guard to - from > 0.01 else { return nil }
        func point(at place: CGFloat) -> CGPoint {
            let index = min(line.count - 2, Int(place))
            return Self.mix(line[index], line[index + 1], place - CGFloat(index))
        }
        return Path { path in
            path.move(to: point(at: from))
            var index = Int(from) + 1
            while CGFloat(index) < to {
                path.addLine(to: line[index])
                index += 1
            }
            path.addLine(to: point(at: to))
        }
    }

    // MARK: The moves

    private mutating func whirl(at time: Double) {
        /// Twice around, and a little too far before it comes to rest.
        func angle(at time: Double) -> CGFloat { 4 * .pi * (1 + CGFloat(Self.spring(time, speed: 4, damping: 0.78) - 1) * Self.end(time, 1.8)) }
        let turned = angle(at: time), followed = angle(at: time - 0.07)
        // The line goes round after the dots, with its foot where it is.
        let ground = line.map(\.y).max() ?? 0
        for index in line.indices {
            let height = (ground - line[index].y) / 0.9
            line[index].x -= 0.13 * height * sin(followed)
            line[index].y = ground - (ground - line[index].y) * (1 - 0.05 * (1 - cos(followed)))
        }
        // Seen from a little above, so the one in front is lower and larger. They rise to clear the line.
        let middle = Self.mix(dots[0].center, dots[1].center, 0.5), radius = (dots[1].center.x - dots[0].center.x) / 2
        let lift = 0.07 * CGFloat(Self.ease(time, 0.3) - Self.ease(time - 0.8, 0.6))
        for (index, side) in [CGFloat(-1), 1].enumerated() {
            let depth = side * sin(turned)
            dots[index].center = CGPoint(x: middle.x + side * radius * cos(turned), y: middle.y - lift + 0.55 * radius * depth)
            dots[index].scale = 1 + 0.22 * depth
        }
    }

    private mutating func write(at time: Double) {
        let gone = Self.ease(time, 0.4, power: 3), written = Self.ease(time - 0.38, 0.66, power: 2)
        shown = time < 0.4 ? CGFloat(gone)...1 : 0...CGFloat(written)
        // It's a loose wave at first, which curls up as it's written.
        if time >= 0.4 { line = Self.pulled(CGFloat(1 - Self.ease(time - 0.46, 0.66)) * 0.8) }
        for index in dots.indices {
            // The line leaves from right to left, as it comes.
            let order = Double(1 - index)
            let leaving = 1 - Self.ease(time - 0.14 - 0.08 * order, 0.14), coming = Self.spring(time - 0.94 - 0.1 * order, speed: 20, damping: 0.5)
            dots[index].scale = max(0, CGFloat(time < 0.4 ? leaving : 1 + (coming - 1) * Double(Self.end(time, 1.5))))
        }
    }

    private mutating func stretch(at time: Double) {
        let amount = CGFloat(Self.ease(time, 0.42) - Self.spring(time - 0.62, speed: 11, damping: 0.55)) * Self.end(time, 1.6)
        line = Self.pulled(amount)
        // They come down to the wave, and are thrown up as it coils again.
        for index in dots.indices {
            dots[index].center.y += 0.1 * amount
            dots[index].center.x += (index == 0 ? -0.05 : 0.07) * amount
        }
    }

    private mutating func wave(at time: Double) {
        let ground = line.map(\.y).max() ?? 0
        /// It sways like a plant under water: the foot stays where it is, and the higher up, the further and the later. All that's
        /// equally high moves together, so the line never gets a corner.
        func sway(_ point: inout CGPoint) {
            let height = (ground - point.y) / 0.9, now = max(0, time - 0.11 * Double(height))
            let swing = sin(now / 0.58 * 2 * .pi) * Self.ease(now, 0.3) * exp(-1.8 * now)
            point.x -= 0.42 * height * CGFloat(swing) * Self.end(time, 1.5)
        }
        for index in line.indices { sway(&line[index]) }
        for index in dots.indices { sway(&dots[index].center) }
    }

    private mutating func bounce(at time: Double) {
        let down = CGFloat(Self.ease(time, 0.2) - Self.spring(time - 0.22, speed: 19, damping: 0.26)) * Self.end(time, 1.2)
        let ground = line.map(\.y).max() ?? 0
        for index in line.indices {
            line[index].y = ground + (line[index].y - ground) * (1 - 0.36 * down)
            line[index].x *= 1 + 0.07 * down
        }
        for index in dots.indices {
            // Pushed down with it, then thrown up, one just after the other.
            let flight = (time - 0.27 - 0.06 * Double(1 - index)) / 0.46
            let hop = flight > 0 && flight < 1 ? CGFloat(4 * flight * (1 - flight)) : 0
            dots[index].center.y += 0.17 * max(0, down) - 0.2 * hop
        }
    }

    /// The line never runs over the dots, but takes them up with it.
    mutating func keepDotsOffLine() {
        let gap = (Self.dotSize + Self.lineWidth) / 2 + 0.02
        for index in dots.indices {
            let x = dots[index].center.x
            for point in line where abs(point.x - x) < gap {
                dots[index].center.y = min(dots[index].center.y, point.y - sqrt(gap * gap - pow(point.x - x, 2)))
            }
        }
    }

    // MARK: Timing

    /// From 0 to 1 in `duration`, slow at both ends.
    static func ease(_ time: Double, _ duration: Double, power: Double = 2.4) -> Double {
        let part = min(1, max(0, time / duration))
        return pow(part, power) / (pow(part, power) + pow(1 - part, power))
    }

    /// From 0 to 1, and over it a few times.
    private static func spring(_ time: Double, speed: Double, damping: Double) -> Double {
        guard time > 0 else { return 0 }
        let swing = speed * sqrt(1 - damping * damping)
        return 1 - exp(-damping * speed * time) * (cos(swing * time) + damping * speed / swing * sin(swing * time))
    }

    /// Takes what's left of a spring's swing away before the move is over.
    private static func end(_ time: Double, _ duration: Double) -> CGFloat { CGFloat(1 - ease(time - duration + 0.35, 0.35)) }

    // MARK: The line

    /// What it was traced from is this wide, with its middle here.
    private static let width: CGFloat = 386, middle = CGPoint(x: 475, y: 328.5)

    /// Turned over, so that it faces left.
    private static func place(_ point: CGPoint) -> CGPoint { CGPoint(x: (middle.x - point.x) / width, y: (point.y - middle.y) / width) }

    /// Points that the drawn line goes through, as they were traced.
    private static let traced: [CGPoint] = [
        (282, 318), (376.2, 259.8), (431.3, 249.9), (468.1, 265.6),
        (477.3, 325.1), (465.5, 409.6), (426.2, 473), (374.6, 492.5), (348.2, 460), (368.8, 398.9), (427.4, 332.8), (514, 273.5), (573.6, 257.4),
        (606.2, 264.9), (618.7, 288.1), (609.5, 329.8), (565.4, 414), (550.6, 471.4), (584.2, 497.1), (638.3, 465.3), (668, 443),
    ].map { CGPoint(x: $0.0, y: $0.1) }

    private static let pointCount = 360

    private static let restingLine: [CGPoint] = {
        let points = traced.map(place), count = points.count
        var curve: [CGPoint] = []
        for index in 0..<count - 1 {
            let from = points[index], to = points[index + 1]
            let before = index > 0 ? points[index - 1] : mix(from, to, -1), after = index + 2 < count ? points[index + 2] : mix(from, to, 2)
            for step in 0..<30 {
                let t = CGFloat(step) / 30
                func value(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                    0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t * t * t)
                }
                curve.append(CGPoint(x: value(before.x, from.x, to.x, after.x), y: value(before.y, from.y, to.y, after.y)))
            }
        }
        curve.append(points[count - 1])
        return evenly(curve)
    }()

    /// How far along the line the top of each letter is.
    private static let tops: [CGFloat] = [2, 12].map { index in
        let top = place(traced[index])
        let nearest = restingLine.indices.min { distance(restingLine[$0], top) < distance(restingLine[$1], top) } ?? 0
        return CGFloat(nearest) / CGFloat(pointCount - 1)
    }

    /// The line pulled out into a long wave, with a crest where each letter has its top.
    private static let pulledLine: [CGPoint] = (0..<pointCount).map { index in
        let place = CGFloat(index) / CGFloat(pointCount - 1)
        let crest = (place - tops[0]) / (tops[1] - tops[0])
        return CGPoint(x: 0.54 - 1.08 * place, y: 0.02 - 0.11 * cos(crest * 2 * .pi))
    }

    /// The line on its way there, as a coil that's pulled: 0 is the logo, 1 the wave, and below 0 it's coiled up more tightly.
    private static func pulled(_ amount: CGFloat) -> [CGPoint] { zip(restingLine, pulledLine).map { mix($0, $1, amount) } }

    /// The same line, with its points equally far apart.
    private static func evenly(_ points: [CGPoint]) -> [CGPoint] {
        let lengths = zip(points, points.dropFirst()).map(distance), step = lengths.reduce(0, +) / CGFloat(pointCount - 1)
        var side = 0, passed: CGFloat = 0
        return (0..<pointCount).map { index in
            let wanted = step * CGFloat(index)
            while side < lengths.count - 1, passed + lengths[side] < wanted {
                passed += lengths[side]
                side += 1
            }
            return mix(points[side], points[side + 1], min(1, (wanted - passed) / lengths[side]))
        }
    }

    private static func distance(_ from: CGPoint, _ to: CGPoint) -> CGFloat { hypot(to.x - from.x, to.y - from.y) }

    private static func mix(_ from: CGPoint, _ to: CGPoint, _ part: CGFloat) -> CGPoint {
        CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
    }
}

/// The tutor's logo. Its eyes follow the pointer. Each time that comes to it, it makes one of its moves, to the end even if the
/// pointer leaves.
struct TutorLogo: View {
    let isHovered: Bool
    /// Where the pointer is on the screen. Replaced in tests.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }

    private struct Playing: Equatable {
        let move: LogoMove
        let start: Date
    }

    @State private var playing: Playing?
    @State private var last: LogoMove?
    @State private var gaze: [CGVector] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 23

    var body: some View {
        TimelineView(.animation(paused: playing == nil)) { timeline in
            let picture = playing.map { LogoPicture.making($0.move, at: timeline.date.timeIntervalSince($0.start), looking: gaze) } ?? .staring(gaze)
            Canvas { context, size in picture.draw(in: context, width: Self.width, size: size) }
        }
        .background(EyeTracker(width: Self.width, pointer: pointer) { gaze = $0 })
        .onChange(of: isHovered) {
            guard isHovered, playing == nil, !reduceMotion else { return }
            let move = LogoMove.next(after: last)
            (playing, last) = (Playing(move: move, start: .now), move)
        }
        .task(id: playing) {
            guard let playing else { return }
            try? await Task.sleep(for: .seconds(playing.move.duration))
            if !Task.isCancelled { self.playing = nil }
        }
        .accessibilityHidden(true)
    }
}

extension LogoPicture {
    /// - Parameters:
    ///   - width: How wide the logo is at rest. Its moves reach out of that.
    ///   - size: What it's drawn in the middle of.
    func draw(in context: GraphicsContext, width: CGFloat, size: CGSize) {
        let scale = CGAffineTransform(translationX: size.width / 2, y: size.height / 2).scaledBy(x: width, y: width)
        if let path { context.stroke(path.applying(scale), with: .foreground, style: StrokeStyle(lineWidth: Self.lineWidth * width, lineJoin: .round)) }
        for dot in dots where dot.scale > 0 {
            let radius = Self.dotSize * dot.scale / 2
            let circle = CGRect(x: dot.center.x - radius, y: dot.center.y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: circle).applying(scale), with: .foreground)
        }
    }
}
