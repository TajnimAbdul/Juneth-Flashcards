import SwiftUI

/// What was just answered, and when that brings the card back.
struct RatingNote: Identifiable {
    let id = UUID()
    let cardID: Card.ID
    let rating: Rating
    /// `nil` when the card comes back in this session.
    let days: Int?
    var place = Place.below

    enum Place {
        /// Under the bottom of the window, where it starts.
        case below
        case shown
        /// Past the right edge of the window.
        case gone
    }

    var nextReview: String {
        switch days {
        case nil: "Next review this session"
        case 1: "Next review tomorrow"
        case let days?: "Next review in \(counted(days, "day"))"
        }
    }
}

extension Rating {
    /// Typed to give the rating once the answer is showing. They sit side by side under the right hand.
    var key: Character {
        switch self {
        case .again: "J"
        case .hard: "K"
        case .good: "L"
        case .easy: ";"
        }
    }

    var color: Color {
        switch self {
        case .again: .again
        case .hard: .hard
        case .good: .good
        case .easy: .easy
        }
    }
}

/// A rectangle of glass in the rating's colour. It comes up from under the bottom of the window into the corner of
/// the stage, and later leaves to the right. A click on it takes the rating back.
struct RatingNoteView: View {
    let note: RatingNote
    let typeface: Typeface
    /// True over a plain white stage, where a light tint would be too pale for white text.
    let isOnWhite: Bool
    let undo: () -> Void
    /// Called once it's been up for long enough, not counting while the pointer is on it.
    let leave: () -> Void

    static let size = CGSize(width: 232, height: 64)
    private static let shape = RoundedRectangle(cornerRadius: Radius.tile)
    private static let stay = Duration.seconds(4)

    @State private var isHovered = false

    var body: some View {
        Button(action: undo) {
            HStack(spacing: Spacing.sm) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(note.rating.label).textStyle(.title.face(typeface))
                    Text(note.nextReview).textStyle(.labelSmall.face(typeface)).opacity(0.9)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 14, weight: .semibold))
                    .rotationEffect(.degrees(isHovered ? -30 : 0))
            }
            .foregroundStyle(.white)
            // Clear glass does nothing to help the text stand out from a bright painting.
            .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
            .padding(.horizontal, Spacing.md)
            .frame(width: Self.size.width, height: Self.size.height)
            .lightsUp(in: Self.shape, .white.opacity(0.16))
            .glassEffect(.clear.tint(note.rating.color.opacity(isOnWhite ? 0.9 : 0.4)).interactive(), in: Self.shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering in withAnimation(Motion.hover) { isHovered = hovering } }
        .help("Undo rating")
        .accessibilityLabel("\(note.rating.label). \(note.nextReview)")
        .accessibilityHint("Undoes the rating")
        .task(id: isHovered) {
            guard !isHovered, (try? await Task.sleep(for: Self.stay)) != nil else { return }
            leave()
        }
    }

    /// All that can be made out of it through the frost.
    static func silhouette(of note: RatingNote) -> some View {
        shape.fill(note.rating.color).frame(width: size.width, height: size.height)
    }
}

extension View {
    /// Puts a note at `frame`, or out of the window on its way in or out. The glass and its silhouette both use this,
    /// so they stay together. It isn't a transition, as glass is gone at once when it's taken away.
    func notePlace(_ note: RatingNote, _ frame: CGRect, in window: CGSize) -> some View {
        self
            .position(x: frame.midX, y: frame.midY)
            .offset(
                x: note.place == .gone ? window.width - frame.minX + Spacing.lg : 0,
                y: note.place == .below ? window.height - frame.minY + Spacing.lg : 0
            )
    }
}
