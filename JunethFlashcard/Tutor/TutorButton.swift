import SwiftUI

extension EnvironmentValues {
    /// Without it, there's no tutor on the screen.
    @Entry var tutor: Tutor?
    /// Brings up the settings over the window.
    @Entry var showSettings: () -> Void = {}
}

/// Opens the chat, from the bottom right corner.
struct TutorButton: View {
    var tint: Color?
    var text = Color.ink
    var muted = Color.inkMuted
    var hoverLight = Color.hoverLight
    let open: () -> Void

    static let size: CGFloat = 40

    var body: some View {
        Button(action: open) {
            ShortcutLabel(shortcut: "⌘J", color: muted) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(text)
                    .frame(width: Self.size, height: Self.size)
            }
            .glassCapsule(tint: tint, hoverLight: hoverLight)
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
    private static let widths: ClosedRange<CGFloat> = 340...430

    private var width: CGFloat { min(Self.widths.upperBound, max(Self.widths.lowerBound, stage.width * 0.38)) }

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
