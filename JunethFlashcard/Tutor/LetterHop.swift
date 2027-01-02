import AppKit

/// The letters of the tutor's answer, which hop one after another when the learner got something right. It goes on from the
/// answer that's being written to the one that stays, and waits for what hasn't been written yet.
final class LetterHop {
    /// What the letters turn to in the air.
    let colors: [NSColor]
    /// When each letter began, from the first one on.
    private var begun: [Double] = []
    private var front = 0.0
    private var last: Double?

    /// How long one letter takes.
    static let duration = 0.52
    /// How far the letters get out of their lines.
    static let room: CGFloat = 16
    /// How many letters a second begin at least, and how long a long answer may take at most.
    private static let pace = 48.0, longest = 1.1

    init(colors: [NSColor]) { self.colors = colors }

    /// Those that can be read on the chat.
    static func readable(_ colors: [RGB], on sheet: RGB) -> [RGB] { colors.filter { abs($0.luminance - sheet.luminance) > 0.28 } }

    struct Pose: Equatable {
        /// Up is less than 0.
        var y: CGFloat = 0
        var angle: CGFloat = 0
        var width: CGFloat = 1
        var height: CGFloat = 1
        /// How much of its colour it has.
        var tint: CGFloat = 0
    }

    /// Lets the next letters begin.
    func advance(to now: Double, letters: Int) {
        let passed = min(0.1, max(0, now - (last ?? now)))
        last = now
        if front < Double(letters) { front = min(Double(letters), front + max(1, passed * max(Self.pace, (Double(letters) - front) / Self.longest * 2))) }
        while begun.count < Int(front) { begun.append(now) }
    }

    /// The letters that are in the air.
    func moving(at now: Double, letters: Int) -> Range<Int>? {
        let end = min(begun.count, letters)
        guard let first = begun.prefix(end).lastIndex(where: { $0 + Self.duration <= now }).map({ $0 + 1 }) ?? (end > 0 ? 0 : nil), first < end else { return nil }
        return first..<end
    }

    func isOver(at now: Double, letters: Int) -> Bool { Int(front) >= letters && moving(at: now, letters: letters) == nil }

    func pose(of letter: Int, at now: Double) -> Pose {
        guard begun.indices.contains(letter) else { return Pose() }
        return Self.pose(at: (now - begun[letter]) / Self.duration, lean: Self.lean(of: letter))
    }

    /// How far a letter turns in the air, each a little differently.
    static func lean(of letter: Int) -> CGFloat { (letter % 2 == 0 ? 1 : -1) * (0.08 + 0.05 * CGFloat(letter % 3)) }

    func color(of letter: Int) -> NSColor? { colors.isEmpty ? nil : colors[letter % colors.count] }

    /// It ducks, jumps, lands and straightens up.
    static func pose(at progress: Double, lean: CGFloat) -> Pose {
        let steps: [(at: Double, pose: Pose)] = [
            (0, Pose()), (0.14, Pose(y: 2, width: 1.05, height: 0.84)), (0.45, Pose(y: -11, angle: lean, width: 1.14, height: 1.16, tint: 1)),
            (0.76, Pose(y: 1, width: 1.04, height: 0.9, tint: 0.15)), (1, Pose())
        ]
        guard progress > 0, progress < 1, let next = steps.firstIndex(where: { $0.at > progress }) else { return Pose() }
        let from = steps[next - 1], to = steps[next], share = (progress - from.at) / (to.at - from.at)
        // It slows down on its way up, and gets faster on its way down.
        let eased: CGFloat = switch next {
        case 2: 1 - (1 - share) * (1 - share)
        case 3: share * share
        default: share * share * (3 - 2 * share)
        }
        func mix(_ path: KeyPath<Pose, CGFloat>) -> CGFloat { from.pose[keyPath: path] + (to.pose[keyPath: path] - from.pose[keyPath: path]) * eased }
        return Pose(y: mix(\.y), angle: mix(\.angle), width: mix(\.width), height: mix(\.height), tint: mix(\.tint))
    }
}

extension CGImage {
    /// The strongest colours in a painting, no two of them alike, brought out as most paintings are dull.
    @concurrent nonisolated func vividColors() async -> [RGB] {
        let columns = 64, rows = max(1, Int((64 * CGFloat(height) / CGFloat(max(1, width))).rounded()))
        guard let context = CGContext(
            data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return [] }
        context.interpolationQuality = .high
        context.draw(self, in: CGRect(x: 0, y: 0, width: columns, height: rows))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return [] }
        func strength(_ color: RGB) -> Double { max(color.red, color.green, color.blue) - min(color.red, color.green, color.blue) }
        let pixels = (0..<columns * rows).map { RGB(red: Double(bytes[$0 * 4]) / 255, green: Double(bytes[$0 * 4 + 1]) / 255, blue: Double(bytes[$0 * 4 + 2]) / 255) }
        var chosen: [RGB] = []
        // Anything weaker is a grey, whose hue doesn't mean much.
        for pixel in pixels.filter({ strength($0) > 0.1 }).sorted(by: { strength($0) > strength($1) }).map(\.vivid) {
            if chosen.allSatisfy({ abs($0.red - pixel.red) + abs($0.green - pixel.green) + abs($0.blue - pixel.blue) > 0.5 }) { chosen.append(pixel) }
            if chosen.count == 5 { break }
        }
        return chosen
    }
}

nonisolated extension RGB {
    /// Brought out: the same hue, but as strong and light as paint from the tube.
    var vivid: RGB {
        var color = HSB(self)
        (color.saturation, color.brightness) = (0.64 + 0.36 * color.saturation, 0.58 + 0.42 * color.brightness)
        return color.rgb
    }
}
