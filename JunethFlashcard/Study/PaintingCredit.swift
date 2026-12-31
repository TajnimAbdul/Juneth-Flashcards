import SwiftUI

/// Who made the painting that's showing.
struct PaintingCredit: View {
    let artwork: Artwork
    let palette: StudyPalette

    var body: some View {
        HStack(spacing: 0) {
            Text(artwork.title)
            // A long title is cut short before the artist's name is.
            Text(" — \(artwork.artist)").layoutPriority(1)
        }
        .textStyle(.labelSmall)
        .lineLimit(1)
        .foregroundStyle(palette.text)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassEffect(.regular.tint(palette.control), in: .capsule)
        .help(artwork.credit)
    }
}
