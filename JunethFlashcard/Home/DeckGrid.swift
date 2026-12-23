import SwiftUI

struct DeckGrid: View {
    let decks: [Deck]
    let folders: [Folder]
    @Binding var naming: Naming?
    let openDeck: (Deck) -> Void
    let openFolder: (Folder) -> Void
    let finishNaming: () -> Void
    let cancelNaming: () -> Void

    var body: some View {
        // Not lazy: hovered tiles lift out of their cell and must draw over their neighbours.
        TileLayout(columns: 3, spacing: Spacing.lg) {
            ForEach(decks) { deck in
                DeckTile(deck: deck, nameField: nameField(for: deck.id, .deckTitle.face(deck.style.typeface))) { openDeck(deck) }
                    .id(deck.id)
                    .transition(Self.arrival)
            }
            ForEach(folders) { folder in
                FolderTile(folder: folder, nameField: nameField(for: folder.id, .deckTitle)) { openFolder(folder) }
                    .id(folder.id)
                    .transition(Self.arrival)
            }
        }
    }

    private static let arrival = AnyTransition.opacity.combined(with: .scale(scale: 0.94))

    private func nameField(for id: UUID, _ style: TextStyle) -> NameField? {
        guard naming?.id == id else { return nil }
        return NameField(
            name: Binding { naming?.name ?? "" } set: { naming?.name = $0 },
            style: style,
            finish: finishNaming,
            cancel: cancelNaming
        )
    }
}

/// Equal columns, filled a row at a time. Tiles keep their identity as they move from one row to another,
/// so they slide over when one is added.
private struct TileLayout: Layout {
    let columns: Int
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let heights = rowHeights(subviews, tile: tileWidth(in: width))
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = tileWidth(in: bounds.width)
        let heights = rowHeights(subviews, tile: width)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            for column in 0..<columns where row * columns + column < subviews.count {
                subviews[row * columns + column].place(
                    at: CGPoint(x: bounds.minX + CGFloat(column) * (width + spacing), y: y),
                    proposal: ProposedViewSize(width: width, height: height)
                )
            }
            y += height + spacing
        }
    }

    private func tileWidth(in width: CGFloat) -> CGFloat {
        max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
    }

    private func rowHeights(_ subviews: Subviews, tile width: CGFloat) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start..<min(start + columns, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
                .max() ?? 0
        }
    }
}

/// Opens a tile when it's clicked, except while it's being named: a field can't be typed in inside a button.
private struct TileButton<Label: View>: View {
    let isEnabled: Bool
    let open: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        if isEnabled {
            Button(action: open) { label }.buttonStyle(.plain).transition(.identity)
        } else {
            label.transition(.identity)
        }
    }
}

/// Lifts on hover to show the deck's first card underneath. Takes the deck's colours and font.
struct DeckTile: View {
    let deck: Deck
    /// Shown in place of the title while the deck is being named.
    let nameField: NameField?
    let open: () -> Void

    @State private var isPointerOver = false
    @Environment(\.colorScheme) private var colorScheme

    private var isHovered: Bool { isPointerOver && nameField == nil }

    var body: some View {
        let palette = CardPalette(deck.style, colorScheme)
        TileButton(isEnabled: nameField == nil, open: open) {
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
        .animation(Motion.hover, value: isHovered)
        .onHover { isPointerOver = $0 }
        .zIndex(isHovered ? 1 : 0)
        .accessibilityLabel(nameField != nil ? "New deck" : "\(deck.title), \(counted(deck.cards.count, "card")), \(deck.progress.percentText) revealed")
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
                if let nameField {
                    nameField
                } else {
                    Text(deck.title).textStyle(.deckTitle.face(deck.style.typeface)).foregroundStyle(palette.ink)
                }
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
            Text(deck.cards.first?.title ?? "Open to write it").textStyle(.title.face(deck.style.typeface)).foregroundStyle(palette.ink).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .modifier(TileCard(fill: palette.isCustom ? palette.background : .surfaceLow, border: palette.border))
    }
}

/// A folder's cards wrapped in a paper ribbon. They fan upward on hover.
struct FolderTile: View {
    let folder: Folder
    /// Shown in place of the title while the folder is being named.
    let nameField: NameField?
    let open: () -> Void

    @Environment(LibraryStore.self) private var store
    @State private var isPointerOver = false

    private var isHovered: Bool { isPointerOver && nameField == nil }

    var body: some View {
        TileButton(isEnabled: nameField == nil, open: open) {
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
        .animation(Motion.hover, value: isHovered)
        .onHover { isPointerOver = $0 }
        .zIndex(isHovered ? 1 : 0)
        .accessibilityLabel(nameField != nil ? "New folder" : "\(folder.title), folder, \(deckCount)")
    }

    private var deckCount: String { counted(store.decks(in: folder).count, "deck") }

    private var frontCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(deckCount).textStyle(.mono).foregroundStyle(Color.ink)
            Spacer(minLength: Spacing.md)
            // The ribbon is drawn past the card's edges, as if wrapped around it.
            VStack(alignment: .leading, spacing: Spacing.xs) {
                if let nameField {
                    nameField
                } else {
                    Text(folder.title).textStyle(.deckTitle).foregroundStyle(Color(light: 0x4E3424, dark: 0xF2E6D8))
                }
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
