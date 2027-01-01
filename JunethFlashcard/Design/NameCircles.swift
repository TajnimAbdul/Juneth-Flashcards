import CoreText
import SwiftUI

/// The app's name, whose letters turn into circles, and back.
struct NameCircles: View, Animatable {
    /// 0 is the name, and 1 is the circles. It goes a little over as they spring into place.
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private static let outlines = NameOutlines(AppInfo.shortName, circles: "Juneth".count, style: .titleLarge)

    var body: some View {
        let isText = progress <= 0
        Text(AppInfo.shortName)
            .opacity(isText ? 1 : 0)
            .overlay { if !isText { NameShape(outlines: Self.outlines, progress: progress) } }
            .textStyle(.titleLarge)
            .fixedSize()
            // What comes after the name makes room.
            .padding(.trailing, isText ? 0 : Self.outlines.extraWidth * progress)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AppInfo.shortName)
    }
}

/// How large the circle of each letter is. It goes by the letter's place in the alphabet, but only by which comes first:
/// by the number itself, T and U would be as good as the same.
nonisolated enum LetterCircles {
    private static let smallest: CGFloat = 4, step: CGFloat = 3

    static func diameters(of word: String) -> [CGFloat] {
        let letters = word.lowercased().unicodeScalars.map(\.value), order = Set(letters).sorted()
        return letters.map { smallest + step * CGFloat(order.firstIndex(of: $0)!) }
    }
}

private nonisolated struct NameShape: Shape {
    let outlines: NameOutlines
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path { outlines.path(progress) }
}

/// The outlines of the letters, each with the points that they go to on their circle.
private nonisolated struct NameOutlines {
    private struct Contour {
        var letter: [CGPoint]
        var circle: [CGPoint]
    }

    /// How much wider the circles are than the letters they come from.
    private(set) var extraWidth: CGFloat = 0
    /// One list for each letter that turns into a circle.
    private var letters: [[Contour]] = []
    /// The rest of the name, which only moves over.
    private var rest = Path()

    private static let gap: CGFloat = 2
    private static let pointCount = 96
    /// How much later than the first letter the last one starts.
    private static let lag = 0.5

    /// The first `count` letters of `name` get a circle.
    @MainActor init(_ name: String, circles count: Int, style: TextStyle) {
        let font = style.nsFont, text = NSAttributedString(string: name, attributes: [.font: font, .tracking: style.tracking])
        let diameters = LetterCircles.diameters(of: String(name.prefix(count)))
        let middle = font.ascender - font.capHeight / 2
        var left: CGFloat = 0, end: CGFloat = 0
        for run in CTLineGetGlyphRuns(CTLineCreateWithAttributedString(text)) as! [CTRun] {
            let all = CFRange(location: 0, length: 0), length = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: length), places = [CGPoint](repeating: .zero, count: length)
            var indices = [CFIndex](repeating: 0, count: length), advances = [CGSize](repeating: .zero, count: length)
            CTRunGetGlyphs(run, all, &glyphs)
            CTRunGetPositions(run, all, &places)
            CTRunGetStringIndices(run, all, &indices)
            CTRunGetAdvances(run, all, &advances)
            for index in 0..<length {
                // Letters are drawn upwards from the baseline, and the screen counts down from the top.
                var place = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: places[index].x, ty: font.ascender)
                guard let outline = CTFontCreatePathForGlyph(font, glyphs[index], &place) else { continue }
                guard indices[index] < count else {
                    rest.addPath(Path(outline))
                    continue
                }
                let radius = diameters[indices[index]] / 2
                letters.append(Self.contours(of: outline, center: CGPoint(x: left + radius, y: middle), radius: radius))
                left += radius * 2 + Self.gap
                end = places[index].x + advances[index].width
            }
        }
        extraWidth = left - Self.gap - end + (rest.isEmpty ? 0 : Self.gap)
    }

    func path(_ progress: Double) -> Path {
        var path = Path()
        for (index, letter) in letters.enumerated() {
            let start = Self.lag * Double(index) / Double(max(1, letters.count - 1))
            let turned = min(1, max(0, progress * (1 + Self.lag) - start)) + max(0, progress - 1)
            for contour in letter {
                path.addLines(zip(contour.letter, contour.circle).map { from, to in
                    CGPoint(x: from.x + (to.x - from.x) * turned, y: from.y + (to.y - from.y) * turned)
                })
                path.closeSubpath()
            }
        }
        path.addPath(rest, transform: CGAffineTransform(translationX: extraWidth * progress, y: 0))
        return path
    }

    /// The outer outline goes to the circle, and a hole, as in an e, closes in its middle.
    private static func contours(of outline: CGPath, center: CGPoint, radius: CGFloat) -> [Contour] {
        let all = lines(of: outline).map(evenly).sorted { abs(area($0)) > abs(area($1)) }
        return all.enumerated().map { index, letter in
            guard index == 0 else { return Contour(letter: letter, circle: letter.map { _ in center }) }
            let direction: CGFloat = area(letter) < 0 ? -1 : 1
            let circle = (0..<pointCount).map { point in
                let angle = direction * 2 * .pi * CGFloat(point) / CGFloat(pointCount)
                return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            }
            // Each point goes to the nearest side of the circle, or the letter would turn inside out on the way.
            let box = outline.boundingBoxOfPath, offset = CGPoint(x: center.x - box.midX, y: center.y - box.midY)
            func distance(_ shift: Int) -> CGFloat {
                letter.indices.reduce(0) { sum, point in
                    let to = circle[(point + shift) % pointCount]
                    return sum + pow(to.x - letter[point].x - offset.x, 2) + pow(to.y - letter[point].y - offset.y, 2)
                }
            }
            let shift = (0..<pointCount).min { distance($0) < distance($1) } ?? 0
            return Contour(letter: letter, circle: letter.indices.map { circle[($0 + shift) % pointCount] })
        }
    }

    private static func lines(of outline: CGPath) -> [[CGPoint]] {
        var contours: [[CGPoint]] = []
        outline.flattened(threshold: 0.02).applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint: contours.append([element.pointee.points[0]])
            case .addLineToPoint: contours[contours.count - 1].append(element.pointee.points[0])
            default: break
            }
        }
        return contours.filter { $0.count > 2 }
    }

    /// The same outline, with its points equally far apart.
    private static func evenly(_ points: [CGPoint]) -> [CGPoint] {
        let ends = points.dropFirst() + [points[0]]
        let lengths = zip(points, ends).map { hypot($1.x - $0.x, $1.y - $0.y) }, step = lengths.reduce(0, +) / CGFloat(pointCount)
        var result: [CGPoint] = [], side = 0, passed: CGFloat = 0
        for index in 0..<pointCount {
            let distance = step * CGFloat(index)
            while side < lengths.count - 1, passed + lengths[side] < distance {
                passed += lengths[side]
                side += 1
            }
            let share = lengths[side] > 0 ? (distance - passed) / lengths[side] : 0, from = points[side], to = ends[ends.startIndex + side]
            result.append(CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share))
        }
        return result
    }

    private static func area(_ points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst() + [points[0]]).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y } / 2
    }
}
