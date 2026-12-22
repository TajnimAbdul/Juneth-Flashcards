import SwiftUI

/// The lower layers of the study screen, from back to front: the painting, the cards, then frosted glass
/// with a window cut out of it. The screen's controls go on top of this view.
///
/// Cards can move anywhere. Outside the opening they pass under the frost.
struct StudyStage<Cards: View, Silhouettes: View>: View, Animatable {
    let painting: Painting
    let blank: Color
    let frost: Color
    /// The opening in the frosted glass.
    let opening: CGRect
    let openingRadius: CGFloat
    let openingBorder: Color
    var progress: Double
    /// The card's centre in window points. The painting spreads from here.
    var center: CGPoint
    @ViewBuilder let cards: Cards
    /// The cards as plain shapes, which is all that can be made out through the frost.
    @ViewBuilder let silhouettes: Silhouettes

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
                canvas(mask).accessibilityHidden(true)
                cards
                frostedGlass(mask)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            // Fades as one picture. Otherwise the cards show through the frost as the screen comes and goes.
            .compositingGroup()
        }
    }

    private func frostedGlass(_ mask: CGImage?) -> some View {
        ZStack(alignment: .topLeading) {
            canvas(mask, isFrosted: true)
            silhouettes.blur(radius: frostRadius)
            frost
            openingShape
                .fill(blank)
                .shadow(color: .ambientShadow.opacity(0.30), radius: 20, y: 14)
                .modifier(Placed(in: opening))
        }
        .mask { Surround(opening: opening, radius: openingRadius).fill(style: FillStyle(eoFill: true)) }
        .overlay(alignment: .topLeading) {
            openingShape.strokeBorder(openingBorder).modifier(Placed(in: opening))
        }
    }

    private var openingShape: RoundedRectangle { RoundedRectangle(cornerRadius: openingRadius) }
    private var frostRadius: CGFloat { 40 }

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
                    .blur(radius: isFrosted ? frostRadius : 0, opaque: true)
                    .overlay { if painting.artwork != nil { Color.paintingScrim } }
                    .mask {
                        if let mask {
                            Image(decorative: mask, scale: 1)
                                .resizable()
                                // Already a new image on every frame, so there's nothing to blend between.
                                .contentTransition(.identity)
                                .blur(radius: isFrosted ? frostRadius : 10)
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

private struct Placed: ViewModifier {
    let rect: CGRect

    init(in rect: CGRect) { self.rect = rect }

    func body(content: Content) -> some View {
        content
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
    }
}

/// Everything around the opening. Fill it with the even-odd rule.
private nonisolated struct Surround: Shape {
    var opening: CGRect
    var radius: CGFloat

    var animatableData: AnimatablePair<CGRect.AnimatableData, CGFloat> {
        get { AnimatablePair(opening.animatableData, radius) }
        set {
            opening.animatableData = newValue.first
            radius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRoundedRect(in: opening, cornerSize: CGSize(width: radius, height: radius), style: .continuous)
        return path
    }
}
