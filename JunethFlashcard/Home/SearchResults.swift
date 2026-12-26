import SwiftUI

/// Takes the place of the home screen's page while there's something in the search field.
struct SearchResults: View {
    let text: String
    let open: (LibraryItem) -> Void
    let openCard: (CardMatch) -> Void

    @Environment(LibraryStore.self) private var store

    /// Tiles are all drawn at once, so a single letter mustn't bring up the whole library.
    private static let mostCards = 60

    var body: some View {
        let matches = store.matches(for: text)
        VStack(spacing: Spacing.xl) {
            if matches.isEmpty {
                VStack(spacing: Spacing.xs) {
                    Text("Nothing found for “\(text)”").textStyle(.titleLarge).foregroundStyle(Color.ink)
                    Text("Search looks at the names of decks and folders, and at both sides of every card.")
                        .textStyle(.body)
                        .foregroundStyle(Color.inkMuted)
                }
                .multilineTextAlignment(.center)
                .padding(.top, 128)
            }
            if !matches.items.isEmpty {
                section(matches.items.contains(where: \.isFolder) ? "Decks and folders" : "Decks") {
                    ForEach(matches.items) { item in
                        switch item {
                        case .deck(let deck): DeckTile(deck: deck, nameField: nil) { open(item) }
                        case .folder(let folder): FolderTile(folder: folder, nameField: nil) { open(item) }
                        }
                    }
                }
            }
            if !matches.cards.isEmpty {
                section("Cards") {
                    ForEach(matches.cards.prefix(Self.mostCards)) { match in
                        MatchTile(match: match, text: text) { openCard(match) }
                    }
                }
                if matches.cards.count > Self.mostCards {
                    Text("Showing the first \(Self.mostCards) of \(matches.cards.count) cards")
                        .textStyle(.body)
                        .foregroundStyle(Color.inkMuted)
                }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder tiles: () -> some View) -> some View {
        VStack(spacing: Spacing.lg) {
            Text(title)
                .textStyle(.title)
                .textCase(.uppercase)
                .tracking(0.75)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            TileLayout { tiles() }.accessibilityElement(children: .contain)
        }
    }
}

/// A card that was found, which opens its deck at that card.
private struct MatchTile: View {
    let match: CardMatch
    let text: String
    let open: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            CardTile(
                card: match.card,
                deck: match.deck,
                isLifted: isHovered,
                // Short enough that the text is within the two lines there's room for.
                line: match.line?.excerpt(around: text, longest: 80, before: 24, after: 80)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .zIndex(isHovered ? 1 : 0)
        .accessibilityLabel("\(match.card.title), card from \(match.deck.title)")
    }
}
