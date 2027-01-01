import AppKit
import SwiftUI

/// Today's review on top, every deck below, or the contents of an open folder, or what a search finds.
struct HomeView: View {
    let studyToday: (Card.ID?) -> Void
    /// Starts at a card, if there is one.
    let study: (Deck, Card.ID?) -> Void
    let openSettings: () -> Void

    @Environment(\.showTutorSettings) private var showTutorSettings
    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.tutor) private var tutor
    @State private var openFolderID: Folder.ID?
    /// The deck or folder whose name is being typed.
    @Environment(\.isUnderSettings) private var isUnderSettings
    @State private var naming: Naming?
    @State private var searchText = ""
    @State private var isTypingSearch = false
    @State private var scroll = ScrollPosition()
    /// Read when a tile is dragged to the edge of the page. Not observed, so the page isn't redrawn as it scrolls.
    @State private var scrollRange = ScrollRange()

    private final class ScrollRange {
        var offset: CGFloat = 0
        var limit: CGFloat = 0
    }
    @State private var carouselPosition = 0.0
    @State private var isChoosingBackup = false
    @State private var isTutorShown = false
    @State private var isWritingToTutor = false
    /// The chat that was closed here, if it has something attached. It's opened again.
    @State private var keptChat: TutorChat.ID?

    private static let contentWidth: CGFloat = 1152

    private var openFolder: Folder? {
        isBinOpen ? .recentlyDeleted : store.folders.first { $0.id == openFolderID }
    }
    private var isBinOpen: Bool { openFolderID == Folder.recentlyDeleted.id }

    /// What to search for. Empty while the page is shown as usual.
    private var query: String { searchText.trimmingCharacters(in: .whitespaces) }

    /// The first few due cards. The carousel shows at most four.
    private var carouselCards: [Card] { Array(store.dueCards.prefix(4)) }

    private var backdrop: Artwork? {
        let cards = carouselCards
        guard !cards.isEmpty else { return store.decks.first?.painting }
        let index = ReviewCarousel.wrapped(Int(carouselPosition.rounded()), count: cards.count)
        return store.deck(containing: cards[index].id)?.painting
    }

    var body: some View {
        ZStack {
            FrostedBackdrop(painting: backdrop)

            page
                .topBar {
                    HomeHeader(
                        folder: openFolder,
                        isSearching: !query.isEmpty,
                        goHome: { open(folder: nil) },
                        search: SearchField(text: $searchText, isTyping: $isTypingSearch),
                        createMenu: createMenu,
                        resume: { studyToday(nil) }
                    )
                }

            SettingsButton(open: showSettings)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(Spacing.lg)

            if let tutor { tutorControls(tutor) }
        }
        // Anywhere that has no menu of its own. The tiles add these choices to theirs.
        .contextMenu { createMenu }
        .draggedTileOnTop()
        .ignoresSafeArea()
        .focusedSceneValue(\.homeActions, isUnderSettings ? nil : actions)
        .sheet(isPresented: $isChoosingBackup) { BackupPicker() }
        .onDisappear(perform: finishNaming)
        // Claude can delete the folder that's open.
        .onChange(of: openFolderID != nil && openFolder == nil) { _, isGone in
            if isGone { openFolderID = nil }
        }
        .onChange(of: isTypingSearch) { if isTypingSearch { finishNaming() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            finishNaming()
        }
    }

    private var actions: HomeActions {
        HomeActions(
            createDeck: isBinOpen ? nil : { createDeck() },
            addFolder: openFolderID == nil ? { addFolder() } : nil,
            restoreFromBackup: restoreFromBackup
        )
    }

    private var createMenu: CreateMenu { CreateMenu(actions: actions) }

    /// The tutor's button in the bottom right corner, or its chat.
    private func tutorControls(_ tutor: Tutor) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Button("Tutor") { showTutor(!isTutorShown) }
                .keyboardShortcut("j")
                .opacity(0)
                .accessibilityHidden(true)
            // Wherever the pointer and the caret are, but not while a tile is being named.
            if isTutorShown, naming == nil {
                Button("Close tutor") { if !tutor.closePopup() { showTutor(false) } }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
            if isTutorShown {
                TutorPanel(
                    tutor: tutor, look: ChatLook(colorScheme), isWriting: $isWritingToTutor,
                    openSettings: showTutorSettings, close: { showTutor(false) }
                )
                .frame(width: TutorPanel.idealWidth)
                .frame(maxHeight: 720)
                .onClickOutside(ignoring: []) { isWritingToTutor = false }
                .padding(.top, TitleBar.height)
                .transition(.offset(y: Spacing.xl).combined(with: .opacity))
            } else {
                TutorButton(tutor: tutor, card: nil, kept: keptChat) { showTutor(true) }.transition(.opacity)
            }
        }
        .padding(isTutorShown ? Spacing.md : Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }

    private func showTutor(_ isShown: Bool) {
        if isShown {
            finishNaming()
            if let tutor, !(tutor.isStaying && tutor.conversation.id == keptChat) { tutor.follow(nil) }
        } else {
            keptChat = tutor.flatMap { $0.isStaying ? $0.conversation.id : nil }
        }
        withAnimation(Motion.settle(0.3)) { isTutorShown = isShown }
        isWritingToTutor = isShown
    }

    /// Everything that scrolls under the top bar.
    private var page: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    if !query.isEmpty {
                        SearchResults(text: query, open: open) { study($0.deck, $0.id) }
                            .frame(maxWidth: Self.contentWidth)
                            .padding(Spacing.xl)
                    } else if isBinOpen {
                        BinContents().frame(maxWidth: Self.contentWidth).padding(Spacing.xl)
                    } else if let openFolder {
                        contents(of: openFolder)
                    } else {
                        hero
                        allDecks
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.automatic)
            .scrollPosition($scroll)
            .onScrollGeometryChange(for: [CGFloat].self) {
                [$0.contentOffset.y + $0.contentInsets.top, $0.contentSize.height + $0.contentInsets.top + $0.contentInsets.bottom - $0.containerSize.height]
            } action: { _, range in
                (scrollRange.offset, scrollRange.limit) = (range[0], range[1])
            }
            .id(query.isEmpty ? openFolderID?.uuidString : "search")
            // A new one may be out of sight below today's review.
            .onChange(of: naming?.id) { _, id in
                guard let id, naming?.isNew == true else { return }
                withAnimation(Motion.settle(0.5)) { reader.scrollTo(id, anchor: .center) }
            }
        }
    }

    /// A deck made inside a folder goes in it.
    private func createDeck() {
        finishNaming()
        endSearch()
        withAnimation(Motion.queue) {
            let deck = store.createDeck(in: openFolderID)
            naming = Naming(id: deck.id, name: deck.title, isNew: true)
        }
    }

    private func addFolder() {
        finishNaming()
        endSearch()
        withAnimation(Motion.queue) {
            let folder = store.createFolder()
            naming = Naming(id: folder.id, name: folder.title, isNew: true)
        }
    }

    private func showSettings() {
        finishNaming()
        openSettings()
    }

    private func restoreFromBackup() {
        finishNaming()
        isChoosingBackup = true
    }

    private func finishNaming() {
        guard let naming else { return }
        self.naming = nil
        store.rename(naming.id, to: naming.name)
    }

    private func cancelNaming() {
        guard let naming else { return }
        withAnimation(Motion.queue) {
            self.naming = nil
            if naming.isNew { store.discardIfEmpty(naming.id) }
        }
    }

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
                    // The arrow keys move the caret while something is typed.
                    isEnabled: naming == nil && !isTypingSearch && !isWritingToTutor,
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
            grid(in: nil)
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.lg)
        .padding(.bottom, Spacing.xl)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline.opacity(0.5)).frame(height: 1) }
    }

    @ViewBuilder private func contents(of folder: Folder) -> some View {
        if store.decks(in: folder).isEmpty {
            VStack(spacing: Spacing.xs) {
                Text("This folder is empty").textStyle(.titleLarge).foregroundStyle(Color.ink)
                Text("Use the + button to create a deck in it, or go back and drag one in.")
                    .textStyle(.body)
                    .foregroundStyle(Color.inkMuted)
            }
            .padding(.top, 160)
        } else {
            grid(in: folder.id).padding(Spacing.xl)
        }
    }

    private func grid(in folder: Folder.ID?) -> some View {
        DeckGrid(
            folder: folder,
            naming: $naming,
            createMenu: createMenu,
            open: open,
            openSettings: showSettings,
            openBin: { open(folder: Folder.recentlyDeleted.id) },
            finishNaming: finishNaming,
            cancelNaming: cancelNaming,
            scroll: { distance in
                scroll.scrollTo(y: min(scrollRange.limit, max(0, scrollRange.offset + distance)))
            }
        )
        .frame(maxWidth: Self.contentWidth)
    }

    private func open(_ item: LibraryItem) {
        switch item {
        case .deck(let deck): study(deck, nil)
        case .folder(let folder): open(folder: folder.id)
        }
    }

    private func open(folder: Folder.ID?) {
        endSearch()
        openFolderID = folder
    }

    private func endSearch() {
        searchText = ""
        isTypingSearch = false
    }
}

/// The choices in the + menu, and in the menu of a right-click anywhere on the home screen.
struct CreateMenu: View {
    let actions: HomeActions

    var body: some View {
        if let addFolder = actions.addFolder {
            Button("New folder", systemImage: "folder.badge.plus", action: addFolder)
        }
        if let createDeck = actions.createDeck {
            Button("New deck", systemImage: "plus.square.on.square", action: createDeck)
        }
    }
}

/// The current card's painting, blurred behind frosted glass.
private struct FrostedBackdrop: View {
    let painting: Artwork?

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
    let isSearching: Bool
    /// Closes the folder and the search.
    let goHome: () -> Void
    let search: SearchField
    let createMenu: CreateMenu
    let resume: () -> Void

    @Environment(LibraryStore.self) private var store
    @Environment(\.hasTrafficLights) private var hasTrafficLights

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Button(action: goHome) {
                AppTitle().foregroundStyle(Color.ink)
            }
            .buttonStyle(.plain)
            .allowsHitTesting(folder != nil || isSearching)
            .help(folder == nil && !isSearching ? "" : "Back to all decks")

            if let folder {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.inkMuted)
                    .accessibilityHidden(true)
                Text(folder.title).textStyle(.titleLarge).foregroundStyle(Color.inkMuted)
            }

            Spacer()

            if folder?.id == Folder.recentlyDeleted.id {
                EmptyBinButton()
            } else {
                search
                HeaderButtons(createMenu: createMenu, resume: folder == nil && !store.isReviewFinished ? resume : nil)
            }
        }
        .padding(.leading, hasTrafficLights ? TitleBar.contentInset : Spacing.xl)
        .padding(.trailing, Spacing.md)
    }
}

private struct ReviewGreeting: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        VStack(spacing: Spacing.xs) {
            // The greeting changes through the day, even if nothing else does.
            TimelineView(.everyMinute) { timeline in
                Text("\(greeting(at: timeline.date)), \(headline)")
                    .textStyle(.display.face(.system))
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(caption)
                .textStyle(.body.face(.system))
                .foregroundStyle(Color.inkMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 896)
    }

    private func greeting(at date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case Calendar.newDayHour..<12: "Good morning"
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
        let held = store.heldBackCount
        return held == 0 ? summary : "\(summary), with \(counted(held, "new card")) saved for later"
    }

    private var summary: String {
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

private struct SettingsButton: View {
    let open: () -> Void

    @Environment(LibraryStore.self) private var store

    var body: some View {
        Button(action: open) {
            Image(systemName: "gearshape")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.ink)
                .glassCircle(40)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if store.backupFolder.hasProblem {
                Circle().fill(Color.hard).frame(width: 10, height: 10).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .help(store.backupFolder.hasProblem ? "Settings. Backups aren't being copied." : "Settings")
        .accessibilityLabel(store.backupFolder.hasProblem ? "Settings, backups aren't being copied" : "Settings")
    }
}
