import SwiftUI

/// The folder of recently deleted things: a wrecked copy of `FolderTile`, stuffed with scrapped cards that fly
/// all over the place on hover.
struct BinTile: View {
    /// Marks that what's being dragged would be deleted.
    var isTarget = false
    /// Shows the tile as it is under the pointer.
    var isLifted = false
    let open: () -> Void

    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPointerOver = false

    private var isHovered: Bool { isPointerOver || isLifted || isTarget }

    /// Where a scrap pokes out from behind the front card, and where it flies to.
    private struct Scrap {
        let size: CGSize
        let rest: (x: CGFloat, y: CGFloat, angle: Double)
        let thrown: (x: CGFloat, y: CGFloat, angle: Double)
    }

    /// From the back to the front.
    private static let scraps = [
        Scrap(size: CGSize(width: 168, height: 100), rest: (-70, -42, -7), thrown: (-122, -72, -24)),
        Scrap(size: CGSize(width: 160, height: 96), rest: (78, -40, 6), thrown: (122, -82, 17)),
        Scrap(size: CGSize(width: 150, height: 92), rest: (92, 40, -8), thrown: (142, 34, -31)),
        Scrap(size: CGSize(width: 158, height: 96), rest: (-88, 42, 8), thrown: (-142, 46, 38)),
        Scrap(size: CGSize(width: 146, height: 88), rest: (6, -46, 3), thrown: (-6, -96, -9)),
        Scrap(size: CGSize(width: 152, height: 90), rest: (14, 48, -4), thrown: (38, 88, 13)),
    ]

    var body: some View {
        Button(action: open) {
            frontCard
                .geometryGroup()
                .compositingGroup()
                .shadow(color: .ambientShadow.opacity(isHovered ? 0.28 : 0.14), radius: isHovered ? 14 : 5, y: isHovered ? 10 : 3)
                .rotationEffect(.degrees(isHovered ? 3.5 : -1.6))
                .scaleEffect(isHovered ? 0.9 : 0.97)
                .offset(y: isHovered ? 6 : 0)
                .animation(spring(), value: isHovered)
                .background { heap }
                .padding(Spacing.lg)
                .background { Color.clear.glassEffect(.regular, in: .rect(cornerRadius: Radius.card)) }
                .overlay {
                    if isTarget {
                        RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.trash, lineWidth: 2)
                    }
                }
                .contentShape(.rect(cornerRadius: Radius.card))
        }
        .buttonStyle(.plain)
        .onHover { isPointerOver = $0 }
        .zIndex(isHovered ? 1 : 0)
        .accessibilityLabel("\(Folder.recentlyDeleted.title), folder, \(count)")
    }

    private var count: String { store.binnedItems.isEmpty ? "Empty" : counted(store.binnedItems.count, "item") }

    /// Each scrap leaves a moment after the last, and overshoots.
    private func spring(after index: Int = 0) -> Animation {
        reduceMotion ? Motion.settle(0.18) : .spring(duration: 0.5, bounce: 0.34).delay(Double(index) * 0.018)
    }

    private var frontCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(count).textStyle(.mono).foregroundStyle(Color.ink)
            Spacer(minLength: Spacing.md)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(Folder.recentlyDeleted.title).textStyle(.deckTitle).foregroundStyle(Color(light: 0x4E3424, dark: 0xF2E6D8))
                Text("Kept for \(BinnedItem.daysKept) days").textStyle(.bodySmall).foregroundStyle(Color(light: 0x765845, dark: 0xCDB8A2))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
            .background {
                // Torn through before it reaches the other side, and hanging loose.
                FolderRibbon()
                    .mask { TornShape(seed: 5, tear: 18).padding(.leading, -20).padding(.vertical, -8) }
                    .padding(.leading, -(Spacing.lg + 4))
                    .padding(.trailing, 6)
                    .rotationEffect(.degrees(2.2), anchor: .leading)
            }
            .padding(.bottom, -Spacing.sm)
        }
        .padding(Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: TileGrid.tileHeight - 2 * Spacing.lg)
        .background { ScrapPaper(fill: .surfaceCard, edge: .hairline, seed: 11) }
    }

    private var heap: some View {
        let looks = looks
        return ZStack {
            ForEach(Self.scraps.indices, id: \.self) { index in
                let scrap = Self.scraps[index], place = isHovered ? scrap.thrown : scrap.rest
                card(looks[index], seed: UInt64(index + 21))
                    .frame(width: scrap.size.width, height: scrap.size.height)
                    .compositingGroup()
                    .shadow(color: .ambientShadow.opacity(0.22), radius: 4, y: 2)
                    .rotationEffect(.degrees(place.angle))
                    .offset(x: place.x, y: place.y)
                    .animation(spring(after: Self.scraps.count - 1 - index), value: isHovered)
            }
        }
        .accessibilityHidden(true)
    }

    /// The colours of what's in the bin, with blank paper to fill the heap.
    private var looks: [(title: String?, palette: CardPalette?, face: Typeface?)] {
        let binned = store.binnedItems.flatMap { item in
            item.decks.map { (title: Optional(item.title), palette: Optional(CardPalette($0.style, colorScheme)), face: $0.style.typeface) }
        }
        return Self.scraps.indices.map { index in
            // The last are at the front of the heap, where they show the most.
            let place = Self.scraps.count - 1 - index
            return place < binned.count ? binned[place] : (nil, nil, nil)
        }
    }

    private func card(_ look: (title: String?, palette: CardPalette?, face: Typeface?), seed: UInt64) -> some View {
        ScrapPaper(
            fill: look.palette?.background ?? (seed % 2 == 0 ? .surfaceMid : .surfaceLow),
            edge: look.palette?.border ?? .hairline,
            seed: seed
        )
        .overlay(alignment: .topLeading) {
            let ink = look.palette?.ink ?? .inkMuted
            VStack(alignment: .leading, spacing: 7) {
                if let title = look.title {
                    Text(title).textStyle(.label.face(look.face)).foregroundStyle(ink).lineLimit(1)
                } else {
                    Capsule().fill(ink.opacity(0.3)).frame(width: 64, height: 5)
                }
                Capsule().fill(ink.opacity(0.16)).frame(width: 96, height: 3)
                Capsule().fill(ink.opacity(0.16)).frame(width: 72, height: 3)
            }
            .padding(Spacing.md)
        }
    }
}
