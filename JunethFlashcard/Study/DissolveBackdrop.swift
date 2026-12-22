import SwiftUI

/// The painting spreading over a blank canvas. It fills the window behind frosted glass,
/// and shows through clearly inside the stage.
struct DissolveBackdrop: View, Animatable {
    let painting: Painting
    let blank: Color
    let frost: Color
    let stage: CGRect
    let stageRadius: CGFloat
    var progress: Double
    /// The card's centre in window points. The painting spreads from here.
    var center: CGPoint

    var animatableData: AnimatablePair<Double, CGPoint.AnimatableData> {
        get { AnimatablePair(progress, center.animatableData) }
        set {
            progress = newValue.first
            center.animatableData = newValue.second
        }
    }

    var body: some View {
        GeometryReader { window in
            let mask = mask(in: window.size)
            ZStack(alignment: .topLeading) {
                canvas(mask, isFrosted: true).overlay(frost)

                RoundedRectangle(cornerRadius: stageRadius)
                    .fill(blank)
                    .frame(width: stage.width, height: stage.height)
                    .shadow(color: .ambientShadow.opacity(0.30), radius: 20, y: 14)
                    .position(x: stage.midX, y: stage.midY)

                canvas(mask)
                    .mask {
                        RoundedRectangle(cornerRadius: stageRadius)
                            .frame(width: stage.width, height: stage.height)
                            .position(x: stage.midX, y: stage.midY)
                    }
            }
        }
        .accessibilityHidden(true)
    }

    private func mask(in size: CGSize) -> CGImage? {
        guard progress > 0.001, progress < 0.999, size.width > 0, size.height > 0 else { return nil }
        return DissolveMask.image(
            progress: progress,
            center: CGPoint(x: center.x / size.width, y: center.y / size.height),
            aspect: size.width / size.height
        )
    }

    /// The frosted copy blurs the painting and its mask separately. Blurring the two
    /// together would turn the transparent areas dark.
    private func canvas(_ mask: CGImage?, isFrosted: Bool = false) -> some View {
        ZStack {
            blank
            if mask != nil || progress >= 0.999 {
                PaintingView(painting: painting)
                    .blur(radius: isFrosted ? 40 : 0, opaque: true)
                    .mask {
                        if let mask {
                            Image(decorative: mask, scale: 1)
                                .resizable()
                                .interpolation(.high)
                                .blur(radius: isFrosted ? 40 : 10)
                                // Keeps the blur from fading the painting at the window's edges.
                                .padding(isFrosted ? -80 : -20)
                        } else {
                            Rectangle()
                        }
                    }
            }
        }
    }
}
