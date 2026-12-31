import SwiftUI

/// What to know before a card in the queue, on a sheet of glass beside its row.
struct CardInfoPanel: View {
    /// Which card it's about, and where its row is, in global coordinates.
    struct Source: Equatable {
        let id: Card.ID
        let row: CGRect

        /// The info button, in the row's bottom corner.
        var button: CGRect {
            let size = Self.buttonSize, inset = Self.buttonInset
            return CGRect(x: row.maxX - inset.trailing - size, y: row.maxY - inset.bottom - size, width: size, height: size)
        }

        static let buttonSize: CGFloat = 26
        /// It ends where the New tag does, and its middle is on the line with the percentage.
        static let buttonInset = EdgeInsets(top: 0, leading: 0, bottom: Spacing.md + (TextStyle.bodySmall.lineHeight - buttonSize) / 2, trailing: Spacing.md)
    }

    let source: Source
    let palette: StudyPalette
    /// Where it can be, in the window's coordinates.
    let room: CGRect
    let showProperties: () -> Void
    let close: () -> Void

    @Environment(LibraryStore.self) private var store
    @State private var height: CGFloat = 0

    static let width: CGFloat = 320

    private var look: PrerequisiteList.Look { .init(palette) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card)
        // As tall as what's in it, and scrolls only when there's no room for that.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }.scrollIndicators(.never)
        }
        .frame(width: Self.width)
        .clipShape(shape)
        // Keeps drags from reaching a card underneath.
        .contentShape(shape)
        .gesture(DragGesture(minimumDistance: 0))
        // As solid as the / menu, to be read over the card and the painting.
        .background(palette.menuSheet, in: shape)
        .glassEffect(.regular, in: shape)
        .overlay(shape.strokeBorder(palette.menuEdge, lineWidth: 0.5).allowsHitTesting(false))
        .floatingShadow(strong: false, dark: palette.sheetScheme == .dark)
        .environment(\.colorScheme, palette.sheetScheme)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        // The button closes it itself.
        .onClickOutside(ignoring: [source.button], perform: close)
        .frame(maxHeight: room.height, alignment: .top)
        // Level with its row, or as near as the window lets it be.
        .offset(x: room.minX, y: max(room.minY, min(source.row.minY, room.maxY - height)))
        .animation(Motion.queue, value: height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Prerequisites")
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Spacing.xs) {
                    Text("Prerequisites").textStyle(.title).foregroundStyle(palette.text).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    RedoPrerequisitesButton(id: source.id, look: look)
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.text)
                            .frame(width: 26, height: 26).lightsUp(in: .circle, palette.hoverLight)
                    }
                    .buttonStyle(.plain)
                    .help("Close")
                    .accessibilityLabel("Close prerequisites")
                }
                // In line with what's under it, as only the cross can be seen.
                .padding(.trailing, -7)
                if let card = store.card(source.id) {
                    CardTitle(card: card, style: .bodySmall).foregroundStyle(palette.muted).lineLimit(2)
                }
            }
            PrerequisiteList(id: source.id, look: look)
            Rectangle().fill(palette.divider).frame(height: 1)
            Button(action: showProperties) {
                Text("Add one, or see more about this card").textStyle(.label).foregroundStyle(palette.muted)
                    .padding(.horizontal, 10).frame(height: 26).lightsUp(in: .capsule, palette.hoverLight)
            }
            .buttonStyle(.plain)
            .padding(.leading, -10)
            .padding(.vertical, -Spacing.xs)
        }
        .padding(Spacing.md)
    }
}
