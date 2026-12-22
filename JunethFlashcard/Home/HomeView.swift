import SwiftUI

/// Today's review on top, every deck below, or the contents of an open folder.
struct HomeView: View {
    let studyToday: (Card.ID?) -> Void
    let study: (Deck) -> Void

    @Environment(LibraryStore.self) private var store
    @State private var openFolder: Folder?
    @State private var wizard: DeckWizard?
    @State private var carouselPosition = 0.0

    private static let contentWidth: CGFloat = 1152

    /// The first few due cards. The carousel shows at most four.
    private var carouselCards: [Card] { Array(store.dueCards.prefix(4)) }

    private var backdrop: Painting {
        let cards = carouselCards
        guard !cards.isEmpty else { return store.decks.first?.painting ?? .alpineDawn }
        let index = ReviewCarousel.wrapped(Int(carouselPosition.rounded()), count: cards.count)
        return store.deck(containing: cards[index].id)?.painting ?? .alpineDawn
    }

    var body: some View {
        ZStack {
            FrostedBackdrop(painting: backdrop)

            ScrollView {
                VStack(spacing: 0) {
                    if let openFolder {
                        DeckGrid(decks: store.decks(in: openFolder), folders: [], openDeck: study, openFolder: { _ in })
                            .frame(maxWidth: Self.contentWidth)
                            .padding(Spacing.xl)
                    } else {
                        hero
                        allDecks
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.automatic)
            .id(openFolder?.id)
            // Pinned, so it stays level with the traffic lights as the decks scroll under it.
            .safeAreaBar(edge: .top, spacing: 0) {
                HomeHeader(
                    folder: openFolder,
                    closeFolder: { openFolder = nil },
                    addCard: addCard,
                    createDeck: createDeck,
                    resume: { studyToday(nil) }
                )
            }

            SettingsMenu()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(Spacing.lg)

            if let wizard {
                DeckWizardView(wizard: wizard) { self.wizard = nil }
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.2), value: wizard?.id)
        // Published to the menu bar, which has nothing to add to while the wizard is open.
        .focusedSceneValue(\.homeActions, wizard == nil ? HomeActions(addCard: addCard, createDeck: createDeck) : nil)
    }

    private func addCard() { wizard = DeckWizard(mode: .addCards) }
    private func createDeck() { wizard = DeckWizard(mode: .createDeck) }

    private var hero: some View {
        VStack(spacing: 0) {
            ReviewGreeting()
                .padding(.bottom, Spacing.xl)
            if store.isReviewFinished {
                SessionSummary()
                    .frame(height: 304)
                    .transition(.opacity)
            } else {
                ReviewCarousel(
                    cards: carouselCards,
                    position: $carouselPosition,
                    isEnabled: wizard == nil,
                    open: { studyToday($0.id) }
                )
                .frame(maxWidth: Self.contentWidth)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.xl)
        .padding(.bottom, 96)
        .frame(minHeight: 620)
        .animation(.easeOut(duration: 0.26), value: store.isReviewFinished)
        // Keeps confetti above the decks as it falls.
        .zIndex(1)
    }

    private var allDecks: some View {
        VStack(spacing: Spacing.lg) {
            Text("All decks")
                .textStyle(.title)
                .textCase(.uppercase)
                .tracking(0.75)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            DeckGrid(
                decks: store.looseDecks,
                folders: store.folders,
                openDeck: study,
                openFolder: { openFolder = $0 }
            )
            .frame(maxWidth: Self.contentWidth)
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.lg)
        .padding(.bottom, Spacing.xl)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline.opacity(0.5)).frame(height: 1) }
    }
}

/// The current card's painting, blurred behind frosted glass.
private struct FrostedBackdrop: View {
    let painting: Painting

    var body: some View {
        ZStack {
            PaintingView(painting: painting)
                .id(painting)
                .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.32), value: painting)
        .blur(radius: 40, opaque: true)
        .overlay(Color.homeFrost)
        .ignoresSafeArea()
    }
}

private struct HomeHeader: View {
    let folder: Folder?
    let closeFolder: () -> Void
    let addCard: () -> Void
    let createDeck: () -> Void
    let resume: () -> Void

    @Environment(\.hasTrafficLights) private var hasTrafficLights

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Button(action: closeFolder) {
                Text(AppInfo.shortName).textStyle(.titleLarge).foregroundStyle(Color.ink)
            }
            .buttonStyle(.plain)
            .allowsHitTesting(folder != nil)
            .help(folder == nil ? "" : "Back to all decks")

            if let folder {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.inkMuted)
                    .accessibilityHidden(true)
                Text(folder.title).textStyle(.titleLarge).foregroundStyle(Color.inkMuted)
            }

            Spacer()

            Menu {
                Button("Add card to deck", systemImage: "rectangle.badge.plus", action: addCard)
                Button("Create new deck", systemImage: "plus.square.on.square", action: createDeck)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.ink)
                    .glassCircle(TitleBar.controlHeight)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Add card or deck")
            .accessibilityLabel("Add card or deck")

            if folder == nil {
                Button(action: resume) {
                    HStack(spacing: Spacing.sm) {
                        Text("Resume study").textStyle(.labelLarge)
                        Image(systemName: "arrow.right").font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, Spacing.panel)
                    .frame(height: TitleBar.controlHeight)
                    .glassCapsule()
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, hasTrafficLights ? TitleBar.contentInset : Spacing.xl)
        .padding(.trailing, Spacing.md)
        .frame(height: TitleBar.height)
    }
}

private struct ReviewGreeting: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        VStack(spacing: Spacing.xs) {
            Text("\(greeting), \(headline)")
                .textStyle(.display.face(.system))
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            Text(caption)
                .textStyle(.body.face(.system))
                .foregroundStyle(Color.inkMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 896)
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }

    private var headline: String {
        store.isReviewFinished
            ? "all reviews done for today"
            : "\(counted(store.dueCards.count, "card")) to review today"
    }

    private var caption: String {
        if store.isReviewFinished {
            let count = store.todaysCards.count
            return count == 0 ? "Nothing is due today" : "You've finished today's review of \(counted(count, "card"))"
        }
        let shown = min(4, store.dueCards.count)
        return shown == 1
            ? "Showing the card in your review queue"
            : "Showing below the first \(shown) cards from your review queue"
    }
}

private struct SettingsMenu: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system

    var body: some View {
        Menu {
            if colorScheme == .dark {
                Button("Switch to light mode", systemImage: "sun.max") { appearance = .light }
            } else {
                Button("Switch to dark mode", systemImage: "moon") { appearance = .dark }
            }
            if store.isReviewFinished {
                Button("Restore review", systemImage: "arrow.counterclockwise", action: store.restoreReview)
            } else {
                Button("Finish review", systemImage: "checkmark.circle", action: store.finishReview)
            }
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.ink)
                .glassCircle(40)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Settings")
        .accessibilityLabel("Settings")
    }
}
