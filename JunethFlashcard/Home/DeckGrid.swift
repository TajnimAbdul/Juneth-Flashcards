import SwiftUI

/// Decks and folders side by side. They can be dragged into another order, and a deck can be dropped in a folder.
struct DeckGrid: View {
    /// The open folder, or `nil` on the home screen.
    let folder: Folder.ID?
    @Binding var naming: Naming?
    /// Goes in every tile's menu, along with its own choices.
    let createMenu: CreateMenu
    let open: (LibraryItem) -> Void
    /// The settings are a deck just before the bin, which can't be moved either.
    let openSettings: () -> Void
    /// Opens the bin, which is the last tile on the home screen and stays there.
    let openBin: () -> Void
    let finishNaming: () -> Void
    let cancelNaming: () -> Void
    /// Scrolls the page around the grid.
    let scroll: (CGFloat) -> Void

    @Environment(LibraryStore.self) private var store
    @State private var grid = TileGrid(width: 0)
    @State private var drag: TileDrag?
    /// The part of the grid that's in view, while a tile is dragged.
    @State private var visible: CGRect?
    @State private var isEmptyingBin = false
    @GestureState private var isHeld = false

    var body: some View {
        let items = arranged
        // Not lazy: hovered tiles lift out of their cell and must draw over their neighbours.
        TileLayout {
            ForEach(items) { item in
                tile(
                    item,
                    nameField: nameField(for: item),
                    // The one being dragged too, though it's hidden, so it carries on from its copy when that lands.
                    isLifted: drag?.item.id == item.id || drag?.folder == item.id,
                    isTarget: drag?.folder == item.id
                )
                    .contextMenu { if naming?.id == item.id { createMenu } else { menu(for: item) } }
                    .opacity(drag?.item.id == item.id ? 0 : 1)
                    .id(item.id)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.94)),
                        // One that was dropped in a folder has already left.
                        removal: drag?.item.id == item.id ? .identity : .opacity.combined(with: .scale(scale: 0.94))
                    ))
            }
            if folder == nil {
                DeckTile(deck: store.settingsDeck, nameField: nil, progress: store.settingsReveal, open: openSettings)
                    .overlay(alignment: .topTrailing) {
                        if store.backupFolder.hasProblem {
                            Circle().fill(Color.hard).frame(width: 12, height: 12).padding(Spacing.sm).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .help(store.backupFolder.hasProblem ? "Backups aren't being copied" : "")
                    .accessibilityHint(store.backupFolder.hasProblem ? "Backups aren't being copied" : "")
                    .contextMenu {
                        Button("Open", systemImage: "arrow.up.forward.square", action: openSettings)
                        Divider()
                        createMenu
                    }
                BinTile(isTarget: drag?.isOverBin == true, open: openBin)
                    .contextMenu {
                        Button("Open", systemImage: "arrow.up.forward.square", action: openBin)
                        Divider()
                        createMenu
                        Divider()
                        Button("Empty…", systemImage: "trash.slash", role: .destructive) { isEmptyingBin = true }
                            .disabled(store.binnedItems.isEmpty)
                    }
            }
        }
        // Otherwise a lone tile is described as filling the whole grid.
        .accessibilityElement(children: .contain)
        .contentShape(.rect)
        .highPriorityGesture(move, isEnabled: naming == nil)
        .anchorPreference(key: DraggedTile.Key.self, value: .bounds) { bounds in
            drag.map { DraggedTile(drag: $0, grid: bounds) }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { grid.width = $0 }
        .onGeometryChange(for: CGRect?.self) { isHeld ? $0.bounds(of: .scrollView) : nil } action: { old, new in
            visible = new
            // The page has scrolled under a pointer that may be holding still.
            if let old, let new, old.minY != new.minY { carry(by: new.minY - old.minY) }
        }
        .onChange(of: isHeld) { if !isHeld { drop() } }
        .task(id: scrollSpeed != 0) {
            while scrollSpeed != 0, !Task.isCancelled {
                scroll(scrollSpeed)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
        .emptyBinAlert(isPresented: $isEmptyingBin)
    }

    @ViewBuilder private func tile(_ item: LibraryItem, nameField: NameField?, isLifted: Bool, isTarget: Bool) -> some View {
        switch item {
        case .deck(let deck): DeckTile(deck: deck, nameField: nameField, isLifted: isLifted) { open(item) }
        case .folder(let folder): FolderTile(folder: folder, nameField: nameField, isLifted: isLifted, isTarget: isTarget) { open(item) }
        }
    }

    // MARK: Menu

    @ViewBuilder private func menu(for item: LibraryItem) -> some View {
        Button("Rename", systemImage: "pencil") {
            finishNaming()
            naming = Naming(id: item.id, name: item.title)
        }
        if folder != nil {
            Button("Move out of folder", systemImage: "folder.badge.minus") {
                withAnimation(Motion.queue) { store.moveDeck(item.id, to: nil) }
            }
        }
        Divider()
        createMenu
        Divider()
        // Without asking, as it can be brought back from the bin.
        Button("Delete", systemImage: "trash", role: .destructive) {
            withAnimation(Motion.queue) { store.delete(item.id) }
        }
    }

    private func nameField(for item: LibraryItem) -> NameField? {
        guard naming?.id == item.id else { return nil }
        let style = if case .deck(let deck) = item { TextStyle.deckTitle.face(deck.style.typeface) } else { TextStyle.deckTitle }
        return NameField(
            name: Binding { naming?.name ?? "" } set: { naming?.name = $0 },
            style: style,
            finish: finishNaming,
            cancel: cancelNaming
        )
    }

    // MARK: Dragging

    /// In the order they'd have if the tile being dragged were dropped now.
    private var arranged: [LibraryItem] {
        let items = store.items(in: folder)
        guard let drag, !drag.isLanding else { return items }
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        return drag.order.compactMap { byID[$0] }
    }

    private var move: some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($isHeld) { _, isHeld, _ in isHeld = true }
            .onChanged { value in
                if drag == nil || drag?.isLanding == true { pickUp(at: value.startLocation) }
                hold(at: value.location)
            }
    }

    private func pickUp(at point: CGPoint) {
        let items = store.items(in: folder)
        guard let index = items.indices.first(where: { grid.frame(at: $0).contains(point) }) else { return drag = nil }
        let corner = grid.frame(at: index).origin
        drag = TileDrag(
            item: items[index],
            grip: CGSize(width: point.x - corner.x, height: point.y - corner.y),
            pointer: point,
            corner: corner,
            order: items.map(\.id)
        )
        withAnimation(Motion.hover) { drag?.scale = 1.03 }
    }

    private func hold(at point: CGPoint) {
        guard var drag, !drag.isLanding else { return }
        let isOverBin = folder == nil && grid.frame(at: drag.order.count + 1).contains(point)
        drag.pointer = point
        drag.corner = CGPoint(x: point.x - drag.grip.width, y: point.y - drag.grip.height)
        self.drag = drag

        let folders = drag.item.isFolder ? [] : store.folders.map(\.id)
        let next = isOverBin ? nil : grid.move(drag.item.id, to: point, in: drag.order, folders: Set(folders))
        var target: Folder.ID?
        var order = drag.order
        switch next {
        case .into(let folder): target = folder
        case .arrange(let arranged): order = arranged
        case nil: break
        }
        guard target != drag.folder || order != drag.order || isOverBin != drag.isOverBin else { return }
        withAnimation(Motion.queue) {
            self.drag?.folder = target
            self.drag?.order = order
            self.drag?.isOverBin = isOverBin
            // Small enough to see what it's going in.
            self.drag?.scale = target == nil && !isOverBin ? 1.03 : 0.5
        }
    }

    private func carry(by distance: CGFloat) {
        guard let drag, !drag.isLanding else { return }
        hold(at: CGPoint(x: drag.pointer.x, y: drag.pointer.y + distance))
    }

    /// Settles the tile in its new place, or sinks it into the folder under it.
    private func drop() {
        guard let drag, !drag.isLanding else { return }
        let target = drag.folder.flatMap { drag.order.firstIndex(of: $0) }
        // The bin and the settings move up into the place that's left.
        let place = grid.frame(at: drag.isOverBin ? drag.order.count : target ?? drag.order.firstIndex(of: drag.item.id) ?? 0)
        let isGoingIn = target != nil || drag.isOverBin
        withAnimation(Motion.queue, completionCriteria: .logicallyComplete) {
            if drag.isOverBin {
                store.delete(drag.item.id)
            } else if let folder = drag.folder {
                store.moveDeck(drag.item.id, to: folder)
            } else {
                store.arrange(drag.order)
            }
            self.drag?.isLanding = true
            // One going in a folder or the bin shrinks into the middle of it.
            self.drag?.corner = isGoingIn
                ? CGPoint(x: place.midX - drag.grip.width, y: place.midY - drag.grip.height)
                : place.origin
            self.drag?.scale = isGoingIn ? 0.2 : 1
            self.drag?.opacity = isGoingIn ? 0 : 1
            self.drag?.folder = nil
            self.drag?.isOverBin = false
        } completion: {
            if self.drag?.id == drag.id { self.drag = nil }
        }
    }

    /// How far to scroll the page each frame, when a tile is held near the top or bottom of it.
    private var scrollSpeed: CGFloat {
        guard isHeld, let drag, !drag.isLanding, let visible else { return 0 }
        let reach: CGFloat = 70
        let above = visible.minY + TitleBar.height + reach - drag.pointer.y
        let below = drag.pointer.y - (visible.maxY - reach)
        if below > 0 { return min(1, below / reach) * 14 }
        if above > 0 { return -min(1, above / reach) * 14 }
        return 0
    }
}

/// A tile that's been picked up. A copy of it follows the pointer, while its own place in the grid is left empty.
struct TileDrag {
    let id = UUID()
    let item: LibraryItem
    /// From the tile's corner to the pointer.
    let grip: CGSize
    /// Where the pointer and the copy's corner are in the grid.
    var pointer: CGPoint
    var corner: CGPoint
    var order: [UUID]
    /// The folder it would go in if it were dropped now.
    var folder: Folder.ID?
    /// Whether it would be deleted instead.
    var isOverBin = false
    var isLanding = false
    var scale = 1.0
    var opacity = 1.0
}

/// The copy under the pointer, handed up by the grid so that the window can draw it over everything else.
struct DraggedTile {
    let drag: TileDrag
    let grid: Anchor<CGRect>

    struct Key: PreferenceKey {
        static var defaultValue: DraggedTile? { nil }
        static func reduce(value: inout DraggedTile?, nextValue: () -> DraggedTile?) { value = value ?? nextValue() }
    }
}

extension View {
    /// Draws the tile being dragged in any `DeckGrid` inside, on top.
    func draggedTileOnTop() -> some View {
        overlayPreferenceValue(DraggedTile.Key.self) { tile in
            GeometryReader { window in
                if let tile {
                    let grid = window[tile.grid]
                    let drag = tile.drag
                    let size = TileGrid(width: grid.width).frame(at: 0).size
                    Group {
                        switch drag.item {
                        case .deck(let deck): DeckTile(deck: deck, nameField: nil, isLifted: true) {}
                        case .folder(let folder): FolderTile(folder: folder, nameField: nil, isLifted: true) {}
                        }
                    }
                    .frame(width: size.width, height: size.height)
                    // Shrinks towards the pointer, so it stays in hand.
                    .scaleEffect(drag.scale, anchor: UnitPoint(x: drag.grip.width / size.width, y: drag.grip.height / size.height))
                    .opacity(drag.opacity)
                    .offset(x: grid.minX + drag.corner.x, y: grid.minY + drag.corner.y)
                    .id(drag.id)
                    .transition(.identity)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
    /// Shows the tile as it is under the pointer.
    var isLifted = false
    /// Shown in place of the percentage in the bin.
    var daysLeft: Int?
    /// For the settings, whose cards have no mastery of their own.
    var progress: Double?
    let open: () -> Void

    @State private var isPointerOver = false
    @Environment(\.colorScheme) private var colorScheme

    private var isHovered: Bool { (isPointerOver || isLifted) && nameField == nil }
    private var percent: String { (progress ?? deck.progress).percentText }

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
        .accessibilityLabel(nameField != nil ? "Name this deck" : "\(deck.title), \(counted(deck.cards.count, "card")), \(percent) revealed")
    }

    private func titleCard(_ palette: CardPalette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(counted(deck.cards.count, "card"))
                    .foregroundStyle(palette.ink)
                Spacer()
                Text(daysLeft.map { "\(counted($0, "day")) left" } ?? percent)
                    .foregroundStyle(palette.muted)
            }
            .textStyle(.mono.face(deck.style.typeface))
            Spacer(minLength: Spacing.md)
            if let nameField {
                nameField
            } else {
                Text(deck.title).textStyle(.deckTitle.face(deck.style.typeface)).foregroundStyle(palette.ink).lineLimit(1)
            }
        }
        .modifier(TileCard(fill: palette.background, border: palette.border))
    }

    private func firstCard(_ palette: CardPalette) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Spacer(minLength: 0)
            Text("First card").textStyle(.labelSmall.face(deck.style.typeface)).foregroundStyle(palette.muted)
            Group {
                if let card = deck.cards.first {
                    CardTitle(card: card, style: .title.face(deck.style.typeface))
                } else {
                    Text("Open to write it").textStyle(.title.face(deck.style.typeface))
                }
            }
            .foregroundStyle(palette.ink)
            .lineLimit(1)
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
    /// Shows the tile as it is under the pointer.
    var isLifted = false
    /// Marks the folder that a deck being dragged would go in.
    var isTarget = false
    /// What was in it, and how long it has left in the bin.
    var binned: (decks: [Deck], daysLeft: Int)?
    let open: () -> Void

    @Environment(LibraryStore.self) private var store
    @State private var isPointerOver = false

    private var isHovered: Bool { (isPointerOver || isLifted) && nameField == nil }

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
                .overlay {
                    if isTarget {
                        RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.accentColor, lineWidth: 2)
                    }
                }
                .contentShape(.rect(cornerRadius: Radius.card))
        }
        .animation(Motion.hover, value: isHovered)
        .onHover { isPointerOver = $0 }
        .zIndex(isHovered ? 1 : 0)
        .accessibilityLabel(nameField != nil ? "Name this folder" : "\(folder.title), folder, \(deckCount)")
    }

    private var deckCount: String { counted((binned?.decks ?? store.decks(in: folder)).count, "deck") }

    private var frontCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(deckCount).foregroundStyle(Color.ink)
                Spacer()
                if let binned { Text("\(counted(binned.daysLeft, "day")) left").foregroundStyle(Color.inkMuted) }
            }
            .textStyle(.mono)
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

struct TileCard: ViewModifier {
    let fill: Color
    let border: Color

    func body(content: Content) -> some View {
        content
            .padding(Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: TileGrid.tileHeight - 2 * Spacing.lg)
            // The border sits behind the content so the folder's ribbon can wrap over it.
            .background(RoundedRectangle(cornerRadius: Radius.tile).fill(fill).strokeBorder(border))
    }
}
