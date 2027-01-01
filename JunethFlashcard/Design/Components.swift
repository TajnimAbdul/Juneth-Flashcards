import SwiftUI

/// A pill naming the deck a card belongs to.
struct DeckBadge: View {
    let title: String
    let palette: CardPalette
    var face: Typeface?
    var style: TextStyle = .labelSmall

    var body: some View {
        Text(title)
            .textStyle(style.face(face))
            .lineLimit(1)
            .foregroundStyle(palette.badgeInk)
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.xs)
            .background(palette.inset, in: .capsule)
            .overlay(Capsule().strokeBorder(palette.badgeBorder))
    }
}

/// Says that a card has never been rated.
struct NewTag: View {
    let palette: CardPalette
    var face: Typeface?

    var body: some View {
        Text("New")
            .textStyle(.labelSmall.face(face))
            .foregroundStyle(palette.tagInk)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(palette.tag, in: .capsule)
            // The card under it takes the clicks.
            .allowsHitTesting(false)
    }
}

/// A painting that fills its frame, cropped to fit. Without one, a plain backdrop.
struct PaintingView: View {
    let painting: Artwork?

    var body: some View {
        Color.clear.overlay {
            // A new view for each painting, so the GPU fades between them. Changing the image of one view
            // would blend the two on the CPU, at full size, for every frame of an animation.
            Group {
                if let painting { ArtworkImage(artwork: painting, size: .backdrop) } else { Color.plainBackdrop }
            }
            .id(painting)
            .transition(.opacity)
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// A button's text or icon on interactive Liquid Glass.
struct GlassLabel<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let hoverLight: Color

    func body(content: Content) -> some View {
        content
            .lightsUp(in: shape, hoverLight)
            .glassEffect(.regular.tint(tint).interactive(), in: shape)
    }
}

extension View {
    func glassCircle(_ diameter: CGFloat, tint: Color? = nil, hoverLight: Color = .hoverLight) -> some View {
        frame(width: diameter, height: diameter).modifier(GlassLabel(shape: .circle, tint: tint, hoverLight: hoverLight))
    }

    func glassCapsule(tint: Color? = nil, hoverLight: Color = .hoverLight) -> some View {
        modifier(GlassLabel(shape: .capsule, tint: tint, hoverLight: hoverLight))
    }

    /// For the label of a small button beside a line of text. It dims when the button can't be used.
    func quietCapsule() -> some View { modifier(QuietCapsule()) }

    /// Lights a button up under the pointer, as Safari's do. Goes before the button's own background, and
    /// makes `shape` the area that can be clicked. The light can be drawn smaller than that with `inset`.
    func lightsUp(in shape: some Shape, _ light: Color = .hoverLight, inset: CGFloat = 0) -> some View {
        modifier(HoverLight(shape: shape, light: light, inset: inset))
    }
}

private struct QuietCapsule: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textStyle(.label)
            .foregroundStyle(Color.ink)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(height: 28)
            .lightsUp(in: .capsule)
            .background(Color.ink.opacity(0.08), in: .capsule)
    }
}

private struct HoverLight<S: Shape>: ViewModifier {
    let shape: S
    let light: Color
    let inset: CGFloat

    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .background {
                shape.fill(light)
                    .padding(inset)
                    .opacity(isHovered && isEnabled ? 1 : 0)
                    .animation(Motion.state, value: isHovered)
            }
            .contentShape(shape)
            .onHover { isHovered = $0 }
    }
}

/// A button's label that opens up under the pointer to show its keyboard shortcut, if it has one.
struct ShortcutLabel<Content: View>: View {
    let shortcut: String?
    let color: Color
    /// Includes the space around it, as the shortcut goes inside the trailing part.
    @ViewBuilder let content: Content

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 0) {
            content
            if isHovered, let shortcut {
                Text(shortcut)
                    .textStyle(.mono.face(.system))
                    .foregroundStyle(color)
                    .fixedSize()
                    .padding(.leading, -Spacing.sm)
                    .padding(.trailing, Spacing.md)
                    .accessibilityHidden(true)
                    // Comes in once there's room, and leaves before the room does.
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.08)),
                        removal: .opacity.animation(Motion.state)
                    ))
            }
        }
        .contentShape(.rect)
        // Animates whatever is around the label too, which has to move over.
        .onHover { hovering in withAnimation(Motion.hover) { isHovered = hovering } }
    }
}

/// The app's name in a top bar, as the label of a button that leads home. Under the pointer, its letters turn into circles.
struct AppTitle: View {
    var hoverLight = Color.hoverLight

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NameCircles(progress: isHovered ? 1 : 0)
            .padding(.horizontal, Spacing.sm)
            .frame(height: TitleBar.controlHeight)
            .lightsUp(in: .capsule, hoverLight)
            .onHover { isHovered = $0 }
            .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.2), value: isHovered)
            // Keeps the name itself where it would be without the room for the light.
            .padding(.horizontal, -Spacing.sm)
    }
}

/// A quiet button that sits inside the glass dock.
struct DockButtonStyle: ButtonStyle {
    /// A `ShortcutLabel` has to be this high itself, or it opens only when the pointer is level with its text.
    static let height: CGFloat = 36

    var padding: CGFloat = Spacing.md
    var hoverLight = Color.hoverLight

    func makeBody(configuration: Configuration) -> some View {
        DockButton(configuration: configuration, padding: padding, hoverLight: hoverLight)
    }

    private struct DockButton: View {
        let configuration: Configuration
        let padding: CGFloat
        let hoverLight: Color
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, padding)
                .frame(height: DockButtonStyle.height)
                .lightsUp(in: .capsule, hoverLight)
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(Motion.state, value: configuration.isPressed)
        }
    }
}

/// The capsule at the bottom of the study screen. It cuts off what's in it, which would show outside as it gets narrower.
struct DockGlass: ViewModifier {
    let tint: Color

    func body(content: Content) -> some View {
        content.padding(6).clipShape(.capsule).glassEffect(.regular.tint(tint), in: .capsule)
    }
}

/// Views on top of each other in the middle, only one of which is shown. It's as big as that one.
struct SwapLayout: Layout {
    let shown: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[shown].sizeThatFits(.unspecified)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews { view.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified) }
    }
}

extension View {
    /// For a view in a `SwapLayout`. It's gone before its room is, and comes in once there's room.
    func swapped(in isShown: Bool) -> some View {
        disabled(!isShown)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
            .animation(isShown ? .easeOut(duration: 0.2).delay(0.08) : Motion.state) { $0.opacity(isShown ? 1 : 0) }
    }
}

struct DockDivider: View {
    var body: some View {
        Rectangle().fill(.foreground.opacity(0.12)).frame(width: 1, height: 16).accessibilityHidden(true)
    }
}

/// Used by round close and reset buttons.
struct QuietCircleButtonStyle: ButtonStyle {
    var diameter: CGFloat
    var fill: Color = .clear

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: diameter, height: diameter)
            .lightsUp(in: .circle)
            .background(fill, in: .circle)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Passes the current hover state to its content.
struct HoverReader<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content
    @State private var isHovered = false

    var body: some View {
        content(isHovered)
            .animation(Motion.state, value: isHovered)
            .onHover { isHovered = $0 }
    }
}
