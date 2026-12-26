import SwiftUI

/// What the open bin shows: everything deleted lately, each with a way back.
struct BinContents: View {
    @Environment(LibraryStore.self) private var store
    @State private var discarding: BinnedItem?

    var body: some View {
        let items = store.binnedItems
        Group {
            if items.isEmpty {
                VStack(spacing: Spacing.xs) {
                    Text("Nothing in here").textStyle(.titleLarge).foregroundStyle(Color.ink)
                    Text("Decks, folders and cards you delete stay here for \(BinnedItem.daysKept) days.")
                        .textStyle(.body)
                        .foregroundStyle(Color.inkMuted)
                }
                .padding(.top, 128)
                .transition(.opacity)
            } else {
                TileLayout {
                    ForEach(items) { item in
                        BinnedTile(item: item, restore: { restore(item) }, discard: { discarding = item })
                            .contextMenu {
                                Button("Restore", systemImage: "arrow.uturn.backward") { restore(item) }
                                Divider()
                                Button("Delete for good…", systemImage: "trash", role: .destructive) { discarding = item }
                            }
                            .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }
        .alert(
            "Delete “\(discarding?.title ?? "")” for good?",
            isPresented: Binding { discarding != nil } set: { if !$0 { discarding = nil } },
            presenting: discarding
        ) { item in
            Button("Delete", role: .destructive) { withAnimation(Motion.queue) { store.discard(item.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You can't undo this.")
        }
    }

    private func restore(_ item: BinnedItem) {
        withAnimation(Motion.queue) { store.restore(item.id) }
    }
}

/// A deleted deck or folder as it looks on the home screen, or a card on its own. Its buttons show under the pointer.
private struct BinnedTile: View {
    let item: BinnedItem
    let restore: () -> Void
    let discard: () -> Void

    @Environment(LibraryStore.self) private var store
    @State private var isHovered = false

    var body: some View {
        let daysLeft = store.daysLeft(for: item)
        Group {
            switch item.content {
            case .deck(let deck):
                DeckTile(deck: deck, nameField: nil, isLifted: isHovered, daysLeft: daysLeft) {}
            case .folder(let folder, let decks):
                FolderTile(folder: folder, nameField: nil, isLifted: isHovered, binned: (decks, daysLeft)) {}
            case .card(let card, let deck):
                CardTile(card: card, deck: deck, isLifted: isHovered, daysLeft: daysLeft)
            }
        }
        // It can't be opened from here.
        .allowsHitTesting(false)
        .background { Color.clear.contentShape(.rect) }
        .overlay(alignment: .bottomTrailing) {
            // Across the bottom edge of the tile, or of a card on its own, clear of the writing.
            buttons
                .padding(.trailing, Spacing.md)
                .offset(x: isCard ? -Spacing.lg : 0, y: isCard ? -14 : 10)
                .opacity(isHovered ? 1 : 0)
                .allowsHitTesting(isHovered)
                .animation(Motion.state, value: isHovered)
        }
        .onHover { isHovered = $0 }
        .zIndex(isHovered ? 1 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.title), \(kind), \(counted(daysLeft, "day")) left")
        .accessibilityAction(named: "Restore", restore)
        .accessibilityAction(named: "Delete for good", discard)
    }

    private var buttons: some View {
        HStack(spacing: Spacing.sm) {
            Button(action: discard) {
                Image(systemName: "trash").font(.system(size: 12, weight: .semibold)).glassCircle(32)
            }
            .help("Delete for good")
            Button(action: restore) {
                Text("Restore").textStyle(.label).fixedSize().padding(.horizontal, 14).frame(height: 32).glassCapsule()
            }
            .help("Put it back where it was")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.ink)
    }

    private var isCard: Bool { if case .card = item.content { true } else { false } }

    private var kind: String {
        switch item.content {
        case .deck: "deck"
        case .folder: "folder"
        case .card(_, let deck): "card from \(deck.title)"
        }
    }
}

/// A card laid out like `DeckTile`, but with no painting around it or cards underneath.
struct CardTile: View {
    let card: Card
    let deck: Deck
    let isLifted: Bool
    /// Shown in the corner in the bin.
    var daysLeft: Int?
    /// Shown under the title when a search found the card by something else that's on it.
    var line: String?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = CardPalette(deck.style, colorScheme), face = deck.style.typeface
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Spacing.md) {
                Text("From \(deck.title)").foregroundStyle(palette.ink)
                Spacer(minLength: 0)
                if let daysLeft { Text("\(counted(daysLeft, "day")) left").foregroundStyle(palette.muted).fixedSize() }
            }
            .textStyle(.mono.face(face))
            .lineLimit(1)
            Spacer(minLength: Spacing.md)
            CardTitle(card: card, style: .deckTitle.face(face), lines: line == nil ? 2 : 1).foregroundStyle(palette.ink).lineLimit(line == nil ? 2 : 1)
            if let line { Text(line).textStyle(.bodySmall.face(face)).foregroundStyle(palette.muted).lineLimit(2) }
        }
        .modifier(TileCard(fill: palette.background, border: palette.border))
        .compositingGroup()
        .shadow(color: .ambientShadow.opacity(isLifted ? 0.24 : 0.10), radius: isLifted ? 16 : 4, y: isLifted ? 14 : 3)
        .offset(y: isLifted ? -8 : 0)
        .padding(Spacing.lg)
        .animation(Motion.hover, value: isLifted)
    }
}

/// Takes the place of the + button while the bin is open.
struct EmptyBinButton: View {
    @Environment(LibraryStore.self) private var store
    @State private var isAsking = false

    var body: some View {
        let isEmpty = store.binnedItems.isEmpty
        Button { isAsking = true } label: {
            Text("Empty")
                .textStyle(.labelLarge)
                .foregroundStyle(Color.ink)
                .padding(.horizontal, Spacing.panel)
                .frame(height: TitleBar.controlHeight)
                .glassCapsule()
        }
        .buttonStyle(.plain)
        .disabled(isEmpty)
        .opacity(isEmpty ? 0.4 : 1)
        .help("Delete everything in here for good")
        .emptyBinAlert(isPresented: $isAsking)
    }
}

extension View {
    func emptyBinAlert(isPresented: Binding<Bool>) -> some View { modifier(EmptyBinAlert(isPresented: isPresented)) }
}

private struct EmptyBinAlert: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(LibraryStore.self) private var store

    func body(content: Content) -> some View {
        content.alert("Delete \(counted(store.binnedItems.count, "item")) for good?", isPresented: $isPresented) {
            Button("Empty", role: .destructive) { withAnimation(Motion.queue) { store.emptyBin() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can't undo this.")
        }
    }
}
