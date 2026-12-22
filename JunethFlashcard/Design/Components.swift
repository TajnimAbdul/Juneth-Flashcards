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

/// A painting that fills its frame, cropped to fit.
struct PaintingView: View {
    let painting: Painting

    var body: some View {
        Color.clear.overlay {
            // A new view for each painting, so the GPU fades between them. Changing the image of one view
            // would blend the two on the CPU, at full size, for every frame of an animation.
            Group {
                switch painting {
                case .bundled(let painting): Image(painting.assetName).resizable().scaledToFill()
                case .artwork(let artwork): ArtworkImage(artwork: artwork, size: .backdrop)
                }
            }
            .id(painting)
            .transition(.opacity)
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// Text or icon on interactive Liquid Glass.
struct GlassLabel<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color?

    func body(content: Content) -> some View {
        content
            .contentShape(shape)
            .glassEffect(.regular.tint(tint).interactive(), in: shape)
    }
}

extension View {
    func glassCircle(_ diameter: CGFloat, tint: Color? = nil) -> some View {
        frame(width: diameter, height: diameter).modifier(GlassLabel(shape: .circle, tint: tint))
    }

    func glassCapsule(tint: Color? = nil) -> some View {
        modifier(GlassLabel(shape: .capsule, tint: tint))
    }
}

/// A quiet button that sits inside the glass dock and highlights on hover, in the dock's text colour.
struct DockButtonStyle: ButtonStyle {
    var padding: CGFloat = Spacing.md

    func makeBody(configuration: Configuration) -> some View { DockButton(configuration: configuration, padding: padding) }

    private struct DockButton: View {
        let configuration: Configuration
        let padding: CGFloat
        @State private var isHovered = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, padding)
                .frame(height: 36)
                .background(.foreground.opacity(isHovered && isEnabled ? 0.07 : 0), in: .capsule)
                .contentShape(.capsule)
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(Motion.state, value: isHovered)
                .animation(Motion.state, value: configuration.isPressed)
                .onHover { isHovered = $0 }
        }
    }
}

struct DockDivider: View {
    var body: some View {
        Rectangle().fill(.foreground.opacity(0.12)).frame(width: 1, height: 16).accessibilityHidden(true)
    }
}

/// Fades to a hover background. Used by round close and reset buttons.
struct QuietCircleButtonStyle: ButtonStyle {
    var diameter: CGFloat
    var fill: Color = .clear

    func makeBody(configuration: Configuration) -> some View {
        HoverReader { isHovered in
            configuration.label
                .frame(width: diameter, height: diameter)
                .background(Color.ink.opacity(isHovered ? 0.07 : 0), in: .circle)
                .background(fill, in: .circle)
                .contentShape(.circle)
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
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
