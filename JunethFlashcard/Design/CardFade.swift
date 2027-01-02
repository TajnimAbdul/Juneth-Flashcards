import SwiftUI

extension View {
    /// Has what's in a card's scroll view fade out where there's more above or below, in place of being cut off.
    ///
    /// - Parameter isOn: Without it, nothing is cut off at the edges either.
    func fadesWhereItGoesOn(_ isOn: Bool = true) -> some View { modifier(CardFade(isOn: isOn)) }
}

struct CardFade: ViewModifier {
    let isOn: Bool

    nonisolated static let height: CGFloat = 32

    /// How much is out of sight at each end, from 0 to 1. It only changes near the ends, so the card isn't drawn again for every
    /// step in between.
    nonisolated struct Hidden: Equatable {
        var above = 0.0
        var below = 0.0

        init() {}

        init(_ scroll: ScrollGeometry) {
            let offset = scroll.contentOffset.y + scroll.contentInsets.top
            // The container is what's left inside the insets.
            (above, below) = (Self.part(offset), Self.part(scroll.contentSize.height - scroll.containerSize.height - offset))
        }

        /// It comes in with the scrolling, so there's none at the very top and bottom.
        private static func part(_ length: CGFloat) -> Double { min(1, max(0, length / CardFade.height)) }
    }

    @State private var hidden = Hidden()

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Hidden.self, of: { Hidden($0) }) { hidden = $1 }
            .mask {
                VStack(spacing: 0) {
                    edge(hidden.above, from: .top, to: .bottom)
                    Color.black
                    edge(hidden.below, from: .bottom, to: .top)
                }
                .padding(isOn ? 0 : -1000)
            }
    }

    private func edge(_ hidden: Double, from start: UnitPoint, to end: UnitPoint) -> some View {
        func stop(_ opacity: Double, _ place: CGFloat) -> Gradient.Stop { .init(color: .black.opacity(isOn ? 1 - hidden * (1 - opacity) : 1), location: place) }
        return LinearGradient(stops: [stop(0, 0), stop(0.15, 0.25), stop(0.5, 0.5), stop(0.85, 0.75), stop(1, 1)], startPoint: start, endPoint: end)
            .frame(height: Self.height)
    }
}
