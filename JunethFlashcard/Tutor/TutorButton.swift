import SwiftUI

extension EnvironmentValues {
    /// Without it, there's no tutor on the screen.
    @Entry var tutor: Tutor?
    /// Brings up the settings over the window.
    @Entry var showSettings: () -> Void = {}
}

/// What a model is named after: an element, set as in the periodic table, or a kind of poem or music.
struct ModelLogo: View {
    let model: TutorModel
    let size: CGFloat

    var body: some View {
        switch model {
        case .haiku: haiku
        // An Italian "little song".
        case .sonnet: note("music.note")
        // A great work, for many voices.
        case .opus: note("music.quarternote.3")
        case .helium, .hydrogen, .neon, .carbon:
            // Helvetica comes with every Mac, and it's what most periodic tables are set in.
            Text(model.element ?? "").font(.custom("Helvetica Neue", fixedSize: size).weight(.bold)).fixedSize()
        }
    }

    /// A poem of three short lines, with 5, 7 and 5 syllables.
    private var haiku: some View {
        VStack(spacing: size * 0.17) {
            ForEach(Array([5.0, 7, 5].enumerated()), id: \.offset) { _, syllables in
                Capsule().frame(width: size * syllables / 7, height: size * 0.13)
            }
        }
    }

    private func note(_ symbol: String) -> some View { Image(systemName: symbol).font(.system(size: size, weight: .semibold)).fixedSize() }
}

/// Opens the chat, from the bottom right corner. It shows the model that the chat has.
struct TutorButton: View {
    let tutor: Tutor
    /// `nil` on the home screen.
    let card: Card.ID?
    let tint: Color?
    let text: Color
    let muted: Color
    let hoverLight: Color
    let open: () -> Void

    /// What a new chat would have.
    @AppStorage private var model: TutorModel

    static let size: CGFloat = 40

    init(
        tutor: Tutor, card: Card.ID?, tint: Color? = nil, text: Color = .ink, muted: Color = .inkMuted, hoverLight: Color = .hoverLight,
        open: @escaping () -> Void
    ) {
        (self.tutor, self.card, self.tint, self.text) = (tutor, card, tint, text)
        (self.muted, self.hoverLight, self.open) = (muted, hoverLight, open)
        _model = AppStorage(wrappedValue: .standard, TutorModel.storageKey, store: tutor.settings)
    }

    var body: some View {
        Button(action: open) {
            ShortcutLabel(shortcut: "⌘J", color: muted) {
                ModelLogo(model: tutor.todaysChat(of: card).flatMap { TutorModel(rawValue: $0.model) } ?? (tutor.models.contains(model) ? model : .standard), size: 17)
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
