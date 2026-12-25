import SwiftUI

enum ThrowDirection: CGFloat { case left = -1, right = 1 }

/// Tosses a finished card off screen in an arc, then calls `onFinish`.
struct ThrownCard<Content: View>: View {
    let direction: ThrowDirection
    /// The width of the window, so the card always clears the edge.
    let distance: CGFloat
    let onFinish: () -> Void
    @ViewBuilder let content: Content

    @State private var progress = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .modifier(ThrowArc(progress: progress, direction: direction.rawValue, distance: distance))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                withAnimation(.linear(duration: Motion.throwDuration(reduced: reduceMotion))) {
                    progress = 1
                } completion: {
                    onFinish()
                }
            }
    }
}

/// Shrinks a deleted card away to nothing as it moves by `travel`, then calls `onFinish`.
struct BinnedCard<Content: View>: View {
    /// How large the card is to begin with.
    let scale: CGFloat
    let travel: CGSize
    let onFinish: () -> Void
    @ViewBuilder let content: Content

    @State private var isGone = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .scaleEffect(isGone ? 0.05 : scale)
            .opacity(isGone ? 0 : 1)
            .offset(isGone ? travel : .zero)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                withAnimation(Motion.bin(reduced: reduceMotion)) { isGone = true } completion: { onFinish() }
            }
    }
}

private struct ThrowArc: ViewModifier, Animatable {
    var progress: Double
    let direction: CGFloat
    let distance: CGFloat

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(1 - 0.1 * progress)
            .rotationEffect(.degrees(77.8 * progress * direction))
            // Rises about 120 points, then falls away.
            .offset(x: 1.15 * distance * progress * direction, y: 1000 * progress * (progress - 0.7))
            .opacity(min(1, (1 - progress) * 8))
    }
}

/// Settles a new card into place as the previous one leaves.
private struct RevealOnAppear: ViewModifier {
    let isEnabled: Bool
    @State private var isRevealed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isSettled = isRevealed || !isEnabled
        content
            .scaleEffect(isSettled ? 1 : 0.95)
            .offset(y: isSettled ? 0 : 8)
            .opacity(isSettled ? 1 : 0.72)
            .onAppear { withAnimation(Motion.reveal(reduced: reduceMotion)) { isRevealed = true } }
    }
}

extension View {
    func revealOnAppear(_ isEnabled: Bool = true) -> some View { modifier(RevealOnAppear(isEnabled: isEnabled)) }
}
