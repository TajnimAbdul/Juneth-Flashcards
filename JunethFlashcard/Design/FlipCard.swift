import SwiftUI

/// Two faces that turn over around the vertical axis. Both faces share the taller one's height.
struct FlipCard<Front: View, Back: View>: View {
    let isFlipped: Bool
    @ViewBuilder let front: Front
    @ViewBuilder let back: Back

    var body: some View {
        MatchedHeightLayout {
            front
                .allowsHitTesting(!isFlipped)
                .accessibilityHidden(isFlipped)
                .modifier(FaceRotation(angle: isFlipped ? 180 : 0))
            back
                .allowsHitTesting(isFlipped)
                .accessibilityHidden(!isFlipped)
                .modifier(FaceRotation(angle: isFlipped ? 0 : -180))
        }
    }
}

/// Rotates a face and hides it once it points away.
private struct FaceRotation: ViewModifier, Animatable {
    var angle: Double

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        content
            .opacity(abs(angle) < 90 ? 1 : 0)
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
    }
}

private struct MatchedHeightLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
        let height = ideal.map(\.height).max() ?? 0
        return CGSize(
            width: proposal.width ?? ideal.map(\.width).max() ?? 0,
            height: min(height, proposal.height ?? .infinity)
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews { subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}
