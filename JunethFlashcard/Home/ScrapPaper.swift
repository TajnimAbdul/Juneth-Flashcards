import SwiftUI

/// Paper that was crumpled up and flattened out again: creased all over, ragged at the edges, with a corner torn off.
struct ScrapPaper: View {
    let fill: Color
    let edge: Color
    /// The same number always gives the same creases and tears.
    let seed: UInt64

    var body: some View {
        let shape = TornShape(seed: seed)
        shape.fill(fill)
            .overlay {
                Canvas { context, size in crumple(&context, size) }.clipShape(shape)
            }
            .overlay { shape.stroke(edge, lineWidth: 1) }
            .accessibilityHidden(true)
    }

    /// Facets that each catch the light differently, drawn on a grid that's been knocked out of line.
    private func crumple(_ context: inout GraphicsContext, _ size: CGSize) {
        var random = SeededRandom(seed: seed)
        let columns = max(2, Int(size.width / 58)), rows = max(2, Int(size.height / 48))
        let cell = CGSize(width: size.width / CGFloat(columns), height: size.height / CGFloat(rows))
        let points = (0...rows).map { row in
            (0...columns).map { column in
                CGPoint(
                    x: (CGFloat(column) + .random(in: -0.36...0.36, using: &random)) * cell.width,
                    y: (CGFloat(row) + .random(in: -0.36...0.36, using: &random)) * cell.height
                )
            }
        }
        // Past the edges, so that the outer facets reach them.
        context.translateBy(x: size.width / 2, y: size.height / 2)
        context.scaleBy(x: 1.35, y: 1.35)
        context.translateBy(x: -size.width / 2, y: -size.height / 2)
        var folds: [(CGPoint, CGPoint)] = []
        context.drawLayer { layer in
            // Paper bends between its creases rather than breaking into flat pieces.
            layer.addFilter(.blur(radius: 5))
            for row in 0..<rows {
                for column in 0..<columns {
                    let (a, b) = (points[row][column], points[row][column + 1])
                    let (c, d) = (points[row + 1][column], points[row + 1][column + 1])
                    let falls = Bool.random(using: &random)
                    folds += [(a, b), (a, c), falls ? (b, c) : (a, d)]
                    for facet in falls ? [[a, b, c], [b, d, c]] : [[a, b, d], [a, d, c]] {
                        var path = Path()
                        path.addLines(facet)
                        path.closeSubpath()
                        let light = Double.random(in: -1...1, using: &random)
                        let shade = (light > 0 ? Color.white : .black).opacity(abs(light) * (light > 0 ? 0.08 : 0.13))
                        layer.fill(path, with: .linearGradient(Gradient(colors: [shade, shade.opacity(0.25)]), startPoint: facet[0], endPoint: facet[2]))
                    }
                }
            }
        }
        // Only some folds were sharp enough to leave a line, and none of them is quite straight.
        for (start, end) in folds where Double.random(in: 0...1, using: &random) < 0.55 {
            let bend = CGPoint(
                x: (start.x + end.x) / 2 + .random(in: -5...5, using: &random),
                y: (start.y + end.y) / 2 + .random(in: -5...5, using: &random)
            )
            var line = Path()
            line.move(to: start)
            line.addQuadCurve(to: end, control: bend)
            let strength = Double.random(in: 0.35...1, using: &random)
            context.stroke(line, with: .color(.black.opacity(0.16 * strength)), lineWidth: 0.8)
            context.stroke(line.offsetBy(dx: 0.7, dy: 0.8), with: .color(.white.opacity(0.09 * strength)), lineWidth: 0.7)
        }
    }
}

/// A sheet with ragged edges and one corner torn off.
struct TornShape: Shape {
    let seed: UInt64
    /// `nil` leaves every corner on.
    var tear: CGFloat? = 26

    func path(in rect: CGRect) -> Path {
        var random = SeededRandom(seed: seed)
        let torn = Int.random(in: 0..<4, using: &random)
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
        ]
        var path = Path()
        for side in 0..<4 {
            let start = corners[side], end = corners[(side + 1) % 4]
            let length = hypot(end.x - start.x, end.y - start.y)
            let along = CGVector(dx: (end.x - start.x) / length, dy: (end.y - start.y) / length)
            // Short of the corners, which are rounded off or torn away.
            let from = side == torn ? tear ?? 7 : 7
            let to = length - ((side + 1) % 4 == torn ? (tear ?? 7) * 1.3 : 7)
            var distance = from
            while distance < to {
                let inward = CGFloat.random(in: 0...1.8, using: &random)
                let point = CGPoint(
                    x: start.x + along.dx * distance - along.dy * inward,
                    y: start.y + along.dy * distance + along.dx * inward
                )
                if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
                distance += .random(in: 7...19, using: &random)
            }
            guard let tear, (side + 1) % 4 == torn else { continue }
            // Across the missing corner, in a few uneven bites.
            let next = corners[(side + 2) % 4]
            let turn = hypot(next.x - end.x, next.y - end.y)
            let a = CGPoint(x: end.x - along.dx * tear * 1.3, y: end.y - along.dy * tear * 1.3)
            let b = CGPoint(x: end.x + (next.x - end.x) / turn * tear, y: end.y + (next.y - end.y) / turn * tear)
            for step in stride(from: 0.2, through: 0.8, by: 0.2) {
                path.addLine(to: CGPoint(
                    x: a.x + (b.x - a.x) * step + .random(in: -3...3, using: &random),
                    y: a.y + (b.y - a.y) * step + .random(in: -3...3, using: &random)
                ))
            }
        }
        path.closeSubpath()
        return path
    }
}

/// Numbers that look random but are the same every time, so paper isn't crumpled afresh as it's redrawn.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
