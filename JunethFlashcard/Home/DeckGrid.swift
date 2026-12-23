import SwiftUI

struct DeckGrid: View {
    let decks: [Deck]
    let folders: [Folder]
    let openDeck: (Deck) -> Void
    let openFolder: (Folder) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: Spacing.lg), count: 3)

    var body: some View {
        // Not lazy: hovered tiles lift out of their cell and must draw over their neighbours.
        let tiles = decks.map(Tile.deck) + folders.map(Tile.folder)
        Grid(horizontalSpacing: Spacing.lg, verticalSpacing: Spacing.lg) {
            ForEach(Array(stride(from: 0, to: tiles.count, by: columns.count)), id: \.self) { start in
                GridRow {
                    ForEach(start..<start + columns.count, id: \.self) { index in
                        if index < tiles.count {
                            view(for: tiles[index])
                        } else {
                            Color.clear.gridCellUnsizedAxes(.vertical)
                        }
                    }
                }
            }
        }
    }

    private enum Tile {
        case deck(Deck)
        case folder(Folder)
    }

    @ViewBuilder private func view(for tile: Tile) -> some View {
        switch tile {
        case .deck(let deck): DeckTile(deck: deck) { openDeck(deck) }
        case .folder(let folder): FolderTile(folder: folder) { openFolder(folder) }
        }
    }
}

/// Lifts on hover to show the deck's first card underneath. Takes the deck's colours and font.
struct DeckTile: View {
    let deck: Deck
    let open: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = CardPalette(deck.style, colorScheme)
        Button(action: open) {
            titleCard(palette)
                .compositingGroup()
                .shadow(
                    color: .ambientShadow.opacity(isHovered ? 0.24 : 0.10),
                    radius: isHovered ? 16 : 4,
                    y: isHovered ? 14 : 3
                )
                .rotationEffect(.degrees(isHovered ? -7 : 0), anchor: .bottomTrailing)
                .offset(x: isHovered ? -14 : 0, y: isHovered ? -22 : 0)
                .background { firstCard(palette).scaleEffect(isHovered ? 1 : 0.98) }
                .padding(Spacing.lg)
                .background {
                    PaintingView(painting: deck.painting)
                        .clipShape(.rect(cornerRadius: Radius.card))
                        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.hairline.opacity(0.7)))
                        .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
                }
                .contentShape(.rect(cornerRadius: Radius.card))
        }
        .buttonStyle(.plain)
        .animation(Motion.hover, value: isHovered)
        .onHover { isHovered = $0 }
        .zIndex(isHovered ? 1 : 0)
        .accessibilityLabel("\(deck.title), \(counted(deck.cards.count, "card")), \(deck.progress.percentText) revealed")
    }

    private func titleCard(_ palette: CardPalette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(counted(deck.cards.count, "card"))
                    .foregroundStyle(palette.ink)
                Spacer()
                Text(deck.progress.percentText)
                    .foregroundStyle(palette.muted)
            }
            .textStyle(.mono.face(deck.style.typeface))
            Spacer(minLength: Spacing.md)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(deck.title).textStyle(.deckTitle.face(deck.style.typeface)).foregroundStyle(palette.ink)
                Text(deck.cards.first?.title ?? "No cards yet").textStyle(.bodySmall.face(deck.style.typeface)).foregroundStyle(palette.muted)
            }
            .lineLimit(1)
        }
        .modifier(TileCard(fill: palette.background, border: palette.border))
    }

    private func firstCard(_ palette: CardPalette) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Spacer(minLength: 0)
            Text("First card").textStyle(.labelSmall.face(deck.style.typeface)).foregroundStyle(palette.muted)
            Text(deck.cards.first?.title ?? "").textStyle(.title.face(deck.style.typeface)).foregroundStyle(palette.ink).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .modifier(TileCard(fill: palette.isCustom ? palette.background : .surfaceLow, border: palette.border))
    }
}

/// A folder's cards wrapped in a paper ribbon. They fan upward on hover.
struct FolderTile: View {
    let folder: Folder
    let open: () -> Void

    @Environment(LibraryStore.self) private var store
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            frontCard
                // Moves as one piece. Without this, the ribbon's text runs ahead of the ribbon mid-hover.
                .geometryGroup()
                .compositingGroup()
                .shadow(
                    color: .ambientShadow.opacity(isHovered ? 0.20 : 0.10),
                    radius: isHovered ? 16 : 4,
                    y: isHovered ? 14 : 3
                )
                .offset(y: isHovered ? -22 : 0)
                .background { backCard(.surfaceLow, scale: isHovered ? 0.985 : 0.98, offset: isHovered ? -13 : 3) }
                .background { backCard(.surfaceMid, scale: isHovered ? 0.965 : 0.96, offset: isHovered ? -5 : 6) }
                .padding(Spacing.lg)
                .glassEffect(.regular, in: .rect(cornerRadius: Radius.card))
                .contentShape(.rect(cornerRadius: Radius.card))
        }
        .buttonStyle(.plain)
        .animation(Motion.hover, value: isHovered)
        .onHover { isHovered = $0 }
        .zIndex(isHovered ? 1 : 0)
        .accessibilityLabel("\(folder.title), folder, \(deckCount)")
    }

    private var deckCount: String { counted(store.decks(in: folder).count, "deck") }

    private var frontCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(deckCount).textStyle(.mono).foregroundStyle(Color.ink)
            Spacer(minLength: Spacing.md)
            // The ribbon is drawn past the card's edges, as if wrapped around it.
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(folder.title).textStyle(.deckTitle).foregroundStyle(Color(light: 0x4E3424, dark: 0xF2E6D8))
                Text("Folder").textStyle(.bodySmall).foregroundStyle(Color(light: 0x765845, dark: 0xCDB8A2))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
            .background { FolderRibbon().padding(.horizontal, -(Spacing.lg + 4)) }
            .padding(.bottom, -Spacing.sm)
        }
        .modifier(TileCard(fill: .surfaceCard, border: .hairline.opacity(0.6)))
    }

    private func backCard(_ fill: Color, scale: CGFloat, offset: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: Radius.tile)
            .fill(fill)
            .strokeBorder(Color.hairline.opacity(0.7))
            .scaleEffect(scale)
            .offset(y: offset)
    }
}

private struct TileCard: ViewModifier {
    let fill: Color
    let border: Color

    func body(content: Content) -> some View {
        content
            .padding(Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 160)
            // The border sits behind the content so the folder's ribbon can wrap over it.
            .background(RoundedRectangle(cornerRadius: Radius.tile).fill(fill).strokeBorder(border))
    }
}
