import SwiftUI

/// The folder of recently deleted things. Unlike the neat stack in `FolderTile`, its cards lie all over the place
/// behind the front one, and spill out on hover. It has grid lines in place of a ribbon.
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

    /// Where a card pokes out from behind the front one, and where it goes on hover.
    private struct Place {
        let size: CGSize
        let rest: (x: CGFloat, y: CGFloat, angle: Double)
        let spilled: (x: CGFloat, y: CGFloat, angle: Double)
    }

    /// From the back to the front.
    private static let places = [
        Place(size: CGSize(width: 168, height: 100), rest: (-70, -42, -7), spilled: (-77, -45, -10)),
        Place(size: CGSize(width: 160, height: 96), rest: (78, -40, 6), spilled: (85, -44, 8)),
        Place(size: CGSize(width: 150, height: 92), rest: (92, 40, -8), spilled: (107, 38, -15)),
        Place(size: CGSize(width: 158, height: 96), rest: (-88, 42, 8), spilled: (-107, 43, 18)),
        Place(size: CGSize(width: 146, height: 88), rest: (6, -46, 3), spilled: (0, -69, -3)),
        Place(size: CGSize(width: 152, height: 90), rest: (14, 48, -4), spilled: (27, 71, 6)),
    ]

    var body: some View {
        Button(action: open) {
            frontCard
                .geometryGroup()
                .compositingGroup()
                .shadow(color: .ambientShadow.opacity(isHovered ? 0.28 : 0.14), radius: isHovered ? 14 : 5, y: isHovered ? 10 : 3)
                .scaleEffect(isHovered ? 0.93 : 1)
                .offset(y: isHovered ? 3 : 0)
                .animation(spring(), value: isHovered)
                .background {
                    if !store.binnedItems.isEmpty { heap.transition(.opacity) }
                }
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

    /// Each card leaves a moment after the last, and overshoots a little.
    private func spring(after index: Int = 0) -> Animation {
        reduceMotion ? Motion.settle(0.18) : .spring(duration: 0.5, bounce: 0.28).delay(Double(index) * 0.018)
    }

    private var frontCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(count).textStyle(.mono).foregroundStyle(Color.ink)
            Spacer(minLength: Spacing.md)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(Folder.recentlyDeleted.title).textStyle(.deckTitle).foregroundStyle(Color.ink)
                Text("Kept for \(BinnedItem.daysKept) days").textStyle(.bodySmall).foregroundStyle(Color.inkMuted)
            }
        }
        .lineLimit(1)
        .modifier(TileCard(fill: .clear, border: .hairline.opacity(0.6)))
        .background {
            GridLines()
                .stroke(Color.ink.opacity(0.07), lineWidth: 1)
                .background(Color.surfaceCard)
                .clipShape(.rect(cornerRadius: Radius.tile))
        }
    }

    private var heap: some View {
        let looks = looks
        return ZStack {
            ForEach(Self.places.indices, id: \.self) { index in
                let place = Self.places[index], position = isHovered ? place.spilled : place.rest
                card(looks[index], isLighter: index.isMultiple(of: 2), isLow: place.rest.y > 0)
                    .frame(width: place.size.width, height: place.size.height)
                    .compositingGroup()
                    .shadow(color: .ambientShadow.opacity(0.22), radius: 4, y: 2)
                    .rotationEffect(.degrees(position.angle))
                    .offset(x: position.x, y: position.y)
                    .animation(spring(after: Self.places.count - 1 - index), value: isHovered)
            }
        }
        .accessibilityHidden(true)
    }

    private struct Look {
        let title: String
        let palette: CardPalette
        let face: Typeface?
    }

    /// What's in the bin, with `nil` for the blank cards that fill the heap.
    private var looks: [Look?] {
        let binned = store.binnedItems.flatMap { item in
            item.decks.map { Look(title: item.title, palette: CardPalette($0.style, colorScheme), face: $0.style.typeface) }
        }
        return Self.places.indices.map { index in
            // The last are at the front of the heap, where they show the most.
            let place = Self.places.count - 1 - index
            return place < binned.count ? binned[place] : nil
        }
    }

    /// The writing goes at the end that shows: the bottom of a card that's low in the heap.
    private func card(_ look: Look?, isLighter: Bool, isLow: Bool) -> some View {
        let ink = look?.palette.ink ?? .inkMuted
        return RoundedRectangle(cornerRadius: Radius.field)
            .fill(look?.palette.background ?? (isLighter ? .surfaceLow : .surfaceMid))
            .strokeBorder(look?.palette.border ?? .hairline)
            .overlay(alignment: isLow ? .bottomLeading : .topLeading) {
                let lines = VStack(alignment: .leading, spacing: 7) {
                    Capsule().fill(ink.opacity(0.16)).frame(width: 96, height: 3)
                    Capsule().fill(ink.opacity(0.16)).frame(width: 72, height: 3)
                }
                VStack(alignment: .leading, spacing: 7) {
                    if isLow { lines }
                    if let look {
                        Text(look.title).textStyle(.label.face(look.face)).foregroundStyle(ink).lineLimit(1)
                    } else {
                        Capsule().fill(ink.opacity(0.3)).frame(width: 64, height: 5)
                    }
                    if !isLow { lines }
                }
                .padding(.horizontal, Spacing.md)
                .padding(.vertical, isLow ? 10 : Spacing.md)
                // Otherwise the front card cuts through the words at rest.
                .opacity(isLow && !isHovered ? 0 : 1)
            }
    }
}

/// Lines that divide a card into squares, as near to 32 points as fits it evenly.
private struct GridLines: Shape {
    func path(in rect: CGRect) -> Path {
        let columns = max(1, (rect.width / 32).rounded()), rows = max(1, (rect.height / 32).rounded())
        var path = Path()
        for column in stride(from: 1, to: columns, by: 1) {
            let x = rect.minX + rect.width * column / columns
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        for row in stride(from: 1, to: rows, by: 1) {
            let y = rect.minY + rect.height * row / rows
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return path
    }
}
