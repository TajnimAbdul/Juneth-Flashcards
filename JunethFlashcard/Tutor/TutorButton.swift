import SwiftUI

extension EnvironmentValues {
    /// Without it, there's no tutor on the screen.
    @Entry var tutor: Tutor?
    /// Brings up the settings over the window, at the tutor's.
    @Entry var showTutorSettings: () -> Void = {}
}

/// What a model is named after: an element, set as in the periodic table, or a kind of music.
struct ModelLogo: View {
    let model: TutorModel
    let size: CGFloat

    var body: some View {
        switch model {
        // An Italian "little song".
        case .sonnet: note("music.note")
        // A great work, for many voices.
        case .opus: note("music.quarternote.3")
        case .helium, .hydrogen, .neon, .carbon:
            // Helvetica comes with every Mac, and it's what most periodic tables are set in.
            Text(model.element ?? "").font(.custom("Helvetica Neue", fixedSize: size).weight(.bold)).fixedSize()
        }
    }

    private func note(_ symbol: String) -> some View { Image(systemName: symbol).font(.system(size: size, weight: .semibold)).fixedSize() }
}

/// Opens the chat, from the bottom right corner. It has the tutor's logo, which looks at the pointer, and moves
/// as that comes to it.
struct TutorButton: View {
    var tint: Color?
    var text = Color.ink
    var hoverLight = Color.hoverLight
    /// Where the pointer is on the screen. Replaced in tests.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    let open: () -> Void

    @State private var isHovered = false

    /// With plenty of room around the logo, as the user asked.
    static let size: CGFloat = 52

    var body: some View {
        Button(action: open) {
            TutorLogo(isHovered: isHovered, pointer: pointer)
                .foregroundStyle(text)
                .glassCircle(Self.size, tint: tint, hoverLight: hoverLight)
                .onHover { isHovered = $0 }
        }
        .buttonStyle(.plain)
        .help("Ask the tutor")
        .accessibilityLabel("Ask the tutor")
    }
}

/// The part of the stage that's left for the card while the chat is open, and the part that the chat takes.
nonisolated struct TutorLayout {
    let stage: CGRect
    let isOpen: Bool

    private static let inset: CGFloat = 12
    /// The least room a card is moved over for. With less than that, the chat goes over it.
    private static let leastForCard: CGFloat = 420
    private static let widths: ClosedRange<CGFloat> = 440...620

    private var width: CGFloat { min(Self.widths.upperBound, max(Self.widths.lowerBound, stage.width * 0.42)) }

    /// - Parameter top: What to stay clear of, above.
    func panel(below top: CGFloat) -> CGRect {
        let y = stage.minY + top
        return CGRect(x: stage.maxX - Self.inset - width, y: y, width: width, height: max(200, stage.maxY - Self.inset - y))
    }

    var card: CGRect {
        let left = stage.width - width - Self.inset
        guard isOpen, left >= Self.leastForCard else { return stage }
        return CGRect(x: stage.minX, y: stage.minY, width: left, height: stage.height)
    }
}
