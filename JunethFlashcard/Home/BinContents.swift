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

/// A deleted deck, folder or card on crumpled paper. Its buttons show under the pointer.
private struct BinnedTile: View {
    let item: BinnedItem
    let restore: () -> Void
    let discard: () -> Void

    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    /// Steady for as long as it's in the bin, and different for each.
    private var seed: UInt64 { withUnsafeBytes(of: item.id.uuid) { $0.load(as: UInt64.self) } }
    private var tilt: Double { Double(seed % 41) / 10 - 2 }

    var body: some View {
        let palette = look
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(kind).foregroundStyle(palette?.ink ?? .ink)
                Spacer()
                Text("\(counted(store.daysLeft(for: item), "day")) left").foregroundStyle(palette?.muted ?? .inkMuted)
            }
            .textStyle(.mono.face(face))
            Spacer(minLength: Spacing.md)
            Text(item.title)
                .textStyle(.deckTitle.face(face))
                .foregroundStyle(palette?.ink ?? Color(light: 0x4E3424, dark: 0xF2E6D8))
                .padding(.trailing, isHovered ? 128 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, palette == nil ? 10 : 0)
                .background {
                    if palette == nil { FolderRibbon().padding(.horizontal, -(Spacing.lg + 4)) }
                }
                .overlay(alignment: .trailing) {
                    buttons(palette)
                        .opacity(isHovered ? 1 : 0)
                        .allowsHitTesting(isHovered)
                }
        }
        .lineLimit(1)
        .padding(Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: TileGrid.tileHeight - 2 * Spacing.lg)
        .background { ScrapPaper(fill: palette?.background ?? .surfaceCard, edge: palette?.border ?? .hairline, seed: seed) }
        .compositingGroup()
        .shadow(color: .ambientShadow.opacity(isHovered ? 0.24 : 0.12), radius: isHovered ? 14 : 5, y: isHovered ? 10 : 3)
        // Straightens out, as if it's been picked up to look at.
        .rotationEffect(.degrees(isHovered ? 0 : tilt))
        .padding(Spacing.lg)
        .contentShape(.rect)
        .animation(Motion.hover, value: isHovered)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Restore", restore)
        .accessibilityAction(named: "Delete for good", discard)
    }

    private func buttons(_ palette: CardPalette?) -> some View {
        let ink = palette?.ink ?? .ink, light = palette?.hoverLight ?? .hoverLight
        return HStack(spacing: Spacing.sm) {
            Button(action: discard) {
                Image(systemName: "trash")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .lightsUp(in: .circle, light)
                    .background(ink.opacity(0.1), in: .circle)
            }
            .help("Delete for good")
            Button(action: restore) {
                Text("Restore")
                    .textStyle(.label)
                    .fixedSize()
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .lightsUp(in: .capsule, light)
                    .background(ink.opacity(0.1), in: .capsule)
            }
            .help("Put it back where it was")
        }
        .buttonStyle(.plain)
        .foregroundStyle(ink)
    }

    /// `nil` for a folder, which has no colours of its own.
    private var look: CardPalette? {
        if case .folder = item.content { nil } else { item.decks.first.map { CardPalette($0.style, colorScheme) } }
    }

    private var face: Typeface? {
        if case .folder = item.content { nil } else { item.decks.first?.style.typeface }
    }

    private var kind: String {
        switch item.content {
        case .deck(let deck): "Deck, \(counted(deck.cards.count, "card"))"
        case .folder(_, let decks): "Folder, \(counted(decks.count, "deck"))"
        case .card(_, let deck): "From \(deck.title)"
        }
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
