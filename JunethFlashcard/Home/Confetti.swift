import SwiftUI

/// Paper confetti that bursts out from behind a card and falls.
@Observable
final class Confetti {
    fileprivate struct Particle {
        var position: CGPoint
        var velocity: CGVector
        var rotation = Double.random(in: 0...(2 * .pi))
        var tilt = Double.random(in: 0...(2 * .pi))
        var wobble = Double.random(in: 0...(2 * .pi))
        var age = 0.0
        let gravity = Double.random(in: 0.19...0.27)
        let spin = Double.random(in: -0.12...0.12)
        let tiltSpeed = Double.random(in: 0.12...0.30)
        let wobbleSpeed = Double.random(in: 0.07...0.15)
        let lifetime = Double.random(in: 95...150)
        let color: Color
        let size: CGSize
        let isRound: Bool

        var opacity: Double {
            let fadeStart = lifetime * 0.68
            return age <= fadeStart ? 1 : max(0, 1 - (age - fadeStart) / (lifetime - fadeStart))
        }
    }

    private(set) var isActive = false
    @ObservationIgnored fileprivate var particles: [Particle] = []
    @ObservationIgnored private var lastStep: Date?

    private static let colors: [Color] = [0xF59E0B, 0xEF4444, 0x10B981, 0x3B82F6, 0x8B5CF6, 0xEC4899, 0x14B8A6, 0xFBBF24]
        .map { RGB($0).color() }

    /// Positions are measured from the centre of the card.
    func burst(from card: CGSize) {
        particles += (0..<84).map { _ in Self.particle(around: card) }
        if !isActive { lastStep = nil }
        isActive = true
    }

    private static func particle(around card: CGSize) -> Particle {
        let halfWidth = card.width / 2
        let halfHeight = card.height / 2
        let along = CGPoint(
            x: .random(in: -(halfWidth - 36)...(halfWidth - 36)),
            y: .random(in: -(halfHeight - 28)...(halfHeight - 28))
        )
        let inset = CGFloat.random(in: 8...32)
        let start = switch Double.random(in: 0..<1) {
        case ..<0.36: CGPoint(x: along.x, y: -halfHeight + inset)
        case ..<0.62: CGPoint(x: -halfWidth + inset, y: along.y)
        case ..<0.88: CGPoint(x: halfWidth - inset, y: along.y)
        default: CGPoint(x: along.x, y: halfHeight - inset)
        }
        let angle = atan2(start.y, start.x) + .random(in: -0.275...0.275)
        let speed = Double.random(in: 5.5...14)
        let isRibbon = Double.random(in: 0..<1) < 0.35
        return Particle(
            position: start,
            velocity: CGVector(dx: cos(angle) * speed, dy: sin(angle) * speed - .random(in: 2.4...6.2)),
            color: colors.randomElement() ?? .orange,
            size: isRibbon
                ? CGSize(width: .random(in: 11...17), height: .random(in: 4...6.5))
                : CGSize(width: .random(in: 6...11), height: .random(in: 6...11)),
            isRound: !isRibbon && Double.random(in: 0..<1) < 0.18
        )
    }

    /// Moves everything forward. One step is a sixtieth of a second, whatever the display's rate.
    fileprivate func advance(to date: Date) {
        let steps = min(3, date.timeIntervalSince(lastStep ?? date) * 60)
        lastStep = date
        guard steps > 0 else { return }
        for index in particles.indices {
            var particle = particles[index]
            let drag = pow(0.985, steps)
            particle.velocity.dx *= drag
            particle.velocity.dy = particle.velocity.dy * drag + particle.gravity * steps
            particle.position.x += (particle.velocity.dx + sin(particle.wobble) * 0.55) * steps
            particle.position.y += particle.velocity.dy * steps
            particle.wobble += particle.wobbleSpeed * steps
            particle.rotation += particle.spin * steps
            particle.tilt += particle.tiltSpeed * steps
            particle.age += steps
            particles[index] = particle
        }
        particles.removeAll { $0.opacity <= 0 }
        if particles.isEmpty { Task { isActive = false } }
    }
}

struct ConfettiView: View {
    let confetti: Confetti

    var body: some View {
        TimelineView(.animation(paused: !confetti.isActive)) { timeline in
            Canvas { context, size in
                confetti.advance(to: timeline.date)
                for particle in confetti.particles {
                    var layer = context
                    layer.opacity = particle.opacity
                    layer.translateBy(x: size.width / 2 + particle.position.x, y: size.height / 2 + particle.position.y)
                    layer.rotate(by: .radians(particle.rotation))
                    layer.scaleBy(x: 1, y: cos(particle.tilt))
                    let rect = CGRect(
                        x: -particle.size.width / 2,
                        y: -particle.size.height / 2,
                        width: particle.size.width,
                        height: particle.size.height
                    )
                    layer.fill(particle.isRound ? Path(ellipseIn: rect) : Path(rect), with: .color(particle.color))
                }
            }
        }
        // Large enough to fall past the window's edges.
        .frame(width: 2400, height: 1800)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
