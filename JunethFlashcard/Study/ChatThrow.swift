import SwiftUI

/// The edge of the tutor's chat, as the card on the stage feels it. The card can be thrown at it, or pushed into it, and
/// bounces off.
nonisolated struct ChatWall: Equatable {
    /// How far to the right the card goes before it touches the chat.
    let gap: CGFloat

    /// How far the card can be pushed in after that.
    static let give: CGFloat = 26
    /// How far the pointer has to go on for it to count as a push.
    static let push: CGFloat = 44
    /// How far the glass comes out to meet the card.
    private static let greeting: CGFloat = 14
    /// How far the glass dents. The whole chat moves for the rest.
    private static let dent: CGFloat = 9
    /// Points a second. A slower card is only being moved.
    private static let throwSpeed: CGFloat = 600

    /// - Parameters:
    ///   - card: The right edge of the card while it's in its place.
    ///   - chat: The left edge of the chat.
    init(card: CGFloat, chat: CGFloat) { gap = max(0, chat - card) }

    /// Where the card is with the pointer this far from where it started. It follows less and less once it's in the chat.
    func travel(_ pointer: CGFloat) -> CGFloat {
        let over = pointer - gap
        return over <= 0 ? pointer : gap + Self.give * (1 - exp(-over / (Self.give * 1.6)))
    }

    /// As far in as a card gets.
    var deepest: CGFloat { gap + Self.give }

    func isTouched(at travel: CGFloat) -> Bool { travel >= gap }

    /// Whether letting go now, without a throw, would ask the tutor.
    func isPushed(by pointer: CGFloat) -> Bool { pointer - gap >= Self.push }

    /// Whether letting go sends the card into the chat.
    /// - Parameter predicted: Where the pointer would have come to rest.
    func isHit(from pointer: CGSize, predicted: CGSize, velocity: CGSize) -> Bool {
        if isPushed(by: pointer.width) { return true }
        return pointer.width > 0 && velocity.width >= Self.throwSpeed && velocity.width > abs(velocity.height) && isPushed(by: predicted.width)
    }

    /// How long a card takes to get there.
    func flight(from travel: CGFloat, speed: CGFloat) -> Double {
        Double(min(0.2, max(0.06, (deepest - travel) / max(1400, speed))))
    }

    /// How far the glass comes out, or is dented if it's below zero.
    func bulge(at travel: CGFloat) -> CGFloat {
        guard gap > 0, travel > 0 else { return max(-Self.dent, min(0, -travel)) }
        let left = gap - travel
        guard left > 0 else { return max(-Self.dent, left) }
        let share = travel / gap
        // It never goes into the card.
        return min(left, Self.greeting * share * share * (3 - 2 * share))
    }

    /// How far the whole chat is pushed.
    func shift(at travel: CGFloat) -> CGFloat { max(0, travel - gap - Self.dent) }

    /// From 0 to 1, how hard the card is pressed against the chat.
    func pressure(at travel: CGFloat) -> CGFloat { min(1, max(0, (travel - gap) / Self.give)) }
}

/// What the card on the stage does to the chat.
struct ChatKnock: Equatable {
    var bulge = GlassBulge()
    /// What would be asked if the card were let go now.
    var offer: String?
    /// Goes up with each card that hits it.
    var hits = 0
}

/// A bulge in the left edge of a sheet of glass, or a dent if `depth` is below zero.
nonisolated struct GlassBulge: Equatable, Animatable {
    var depth: CGFloat = 0
    /// Its middle, from the top of the glass.
    var y: CGFloat = 0
    /// How far it reaches above and below that.
    var reach: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(depth, AnimatablePair(y, reach)) }
        set { (depth, y, reach) = (newValue.first, newValue.second.first, newValue.second.second) }
    }
}

/// A rounded rectangle whose left edge can bulge.
nonisolated struct BulgingRectangle: InsettableShape {
    /// The least room the edge takes to come all the way out, and to go back in. With less, it would have a kink.
    private static let shortestSide: CGFloat = 130

    let radius: CGFloat
    var bulge: GlassBulge
    /// How far down the glass its own top is, as `bulge` is measured from there.
    var top: CGFloat = 0
    private var inset: CGFloat = 0

    init(radius: CGFloat, bulge: GlassBulge, top: CGFloat = 0) {
        (self.radius, self.bulge, self.top) = (radius, bulge, top)
    }

    var animatableData: GlassBulge.AnimatableData {
        get { bulge.animatableData }
        set { bulge.animatableData = newValue }
    }

    func inset(by amount: CGFloat) -> BulgingRectangle {
        var shape = self
        shape.inset += amount
        return shape
    }

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset), radius = max(0, radius - inset)
        let plain = RoundedRectangle(cornerRadius: radius).path(in: rect)
        // The corners stay as they are. They're smoothed, so they take more of the edge than their radius.
        let corner = radius * 1.6, y = rect.minY + bulge.y - top - inset
        let highest = rect.minY + corner, lowest = rect.maxY - corner, side = min(Self.shortestSide, (lowest - highest) / 2)
        guard side > 10 else { return plain }
        // It follows the card only as far as there's room for both sides, and goes flat as the card leaves it behind.
        let middle = min(lowest - side, max(highest + side, y)), reach = max(side, bulge.reach)
        let near = 1 - min(1, abs(y - middle) / reach), depth = bulge.depth * near * near * (3 - 2 * near) * side / Self.shortestSide
        guard abs(depth) > 0.05 else { return plain }
        let start = max(highest, middle - reach), end = min(lowest, middle + reach), tip = rect.minX - depth
        // Closed on the side that joins it to the sheet, or that's cut away.
        let back = rect.minX + (depth > 0 ? 1 : -1) * 4
        var wave = Path()
        wave.move(to: CGPoint(x: back, y: start))
        wave.addLine(to: CGPoint(x: rect.minX, y: start))
        wave.addCurve(
            to: CGPoint(x: tip, y: middle),
            control1: CGPoint(x: rect.minX, y: start + (middle - start) * 0.5), control2: CGPoint(x: tip, y: middle - (middle - start) * 0.5)
        )
        wave.addCurve(
            to: CGPoint(x: rect.minX, y: end),
            control1: CGPoint(x: tip, y: middle + (end - middle) * 0.5), control2: CGPoint(x: rect.minX, y: end - (end - middle) * 0.5)
        )
        wave.addLine(to: CGPoint(x: back, y: end))
        wave.closeSubpath()
        return depth > 0 ? plain.union(wave) : plain.subtracting(wave)
    }
}

extension View {
    /// Squashes a card against the chat, and rocks it as it comes off.
    func pressedOnChat(_ pressure: CGFloat, tilt: Double) -> some View {
        scaleEffect(x: 1 - 0.035 * pressure, y: 1 + 0.015 * pressure, anchor: .trailing).rotationEffect(.degrees(tilt))
    }
}
