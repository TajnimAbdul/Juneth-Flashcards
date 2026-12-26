import SwiftUI

/// A sheet for finding a painting in the Art Institute of Chicago's collection. It's in the colours
/// of the deck's cards.
struct PaintingPicker: View {
    let palette: StudyPalette
    let choose: (Artwork) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = PaintingSearch()
    @State private var text = ""
    @State private var isNearEnd = true

    private static let size = CGSize(width: 920, height: 640)
    /// How far from the end of the grid the next page starts to load.
    private static let loadingDistance: CGFloat = 600
    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        VStack(spacing: 0) {
            header
            results
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(card.background)
        .presentationBackground(card.background)
        .environment(\.colorScheme, palette.sheetScheme)
        .task(id: text) {
            if !text.isEmpty {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
            }
            await search.start(text)
        }
        .onChange(of: LoadPoint(isNearEnd: isNearEnd, page: search.nextPage)) { _, point in
            if point.isNearEnd, !search.didFail { loadMore() }
        }
    }

    private var card: CardPalette { palette.card }

    private struct LoadPoint: Equatable {
        let isNearEnd: Bool
        let page: Int?
    }

    private func loadMore() { Task { await search.loadMore() } }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Spacing.md) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(card.ink)
            }
            .buttonStyle(QuietCircleButtonStyle(diameter: 32, fill: card.ink.opacity(0.10)))
            .keyboardShortcut(.cancelAction)
            .help("Close")
            .accessibilityLabel("Close")

            Text("Art Institute of Chicago")
                .textStyle(.titleLarge)
                .foregroundStyle(card.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            searchField
        }
        .padding(Spacing.md)
    }

    private var searchField: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(card.muted)
                .accessibilityHidden(true)
            TextField("Search paintings", text: $text, prompt: Text("Search paintings (e.g. trains, ocean)").foregroundStyle(card.muted))
                .textFieldStyle(.plain)
                .labelsHidden()
                .font(Font(TextStyle.body.nsFont))
                .foregroundStyle(card.ink)
            if search.isLoading { ProgressView().controlSize(.mini) }
        }
        .padding(.horizontal, Spacing.md)
        .frame(width: 340, height: 36)
        .background(card.ink.opacity(0.08), in: .capsule)
        .overlay(Capsule().strokeBorder(card.ink.opacity(0.12)))
    }

    // MARK: Results

    private var results: some View {
        ScrollView {
            LazyVGrid(columns: Self.columns, spacing: 12) {
                ForEach(search.artworks) { artwork in
                    Button {
                        choose(artwork)
                        dismiss()
                    } label: {
                        ArtworkTile(artwork: artwork)
                    }
                    .buttonStyle(.plain)
                }
            }
            if search.didFail, !search.artworks.isEmpty { failure.padding(Spacing.lg) }
        }
        .contentMargins([.horizontal, .bottom], Spacing.md, for: .scrollContent)
        .onScrollGeometryChange(for: Bool.self) { scroll in
            scroll.contentOffset.y + scroll.containerSize.height > scroll.contentSize.height - Self.loadingDistance
        } action: { _, isNear in
            isNearEnd = isNear
        }
        // Back to the top for a new search.
        .id(search.query)
        .overlay {
            if search.artworks.isEmpty {
                if search.didFail {
                    failure
                } else if search.isLoading {
                    ProgressView()
                } else if let query = search.query {
                    Text("No paintings found for “\(query)”").textStyle(.body).foregroundStyle(card.muted)
                }
            }
        }
    }

    private var failure: some View {
        VStack(spacing: Spacing.sm) {
            Text("Couldn't reach the museum").textStyle(.body).foregroundStyle(card.muted)
            Button(action: loadMore) {
                Text("Try again").textStyle(.label).foregroundStyle(card.ink)
            }
            .buttonStyle(DockButtonStyle(hoverLight: palette.hoverLight))
        }
        .frame(maxWidth: .infinity)
    }
}

/// A painting in the picker's grid, with its artist in the corner.
private struct ArtworkTile: View {
    let artwork: Artwork

    var body: some View {
        HoverReader { isHovered in
            Color.ink.opacity(0.06)
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay { ArtworkImage(artwork: artwork, size: .thumbnail) }
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                }
                .overlay(alignment: .bottomLeading) {
                    Text(artwork.artist)
                        .textStyle(.label)
                        .lineLimit(1)
                        .foregroundStyle(.white)
                        .padding(10)
                }
                .overlay(Color.hoverLight.opacity(isHovered ? 1 : 0))
                .clipShape(.rect(cornerRadius: Radius.field))
                .contentShape(.rect(cornerRadius: Radius.field))
        }
        .help([artwork.credit, artwork.date].compactMap(\.self).joined(separator: ", "))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(artwork.title), \(artwork.artist)")
        .accessibilityAddTraits(.isButton)
    }
}

/// Fills its frame with an artwork, fading from a rough preview to the real thing. Clip it to the frame.
struct ArtworkImage: View {
    enum Size { case thumbnail, backdrop }

    let artwork: Artwork
    let size: Size
    @State private var image: CGImage?

    init(artwork: Artwork, size: Size) {
        self.artwork = artwork
        self.size = size
        let images = ArtworkImages.shared
        _image = State(initialValue: size == .thumbnail ? images.cachedThumbnail(of: artwork) : images.cachedBackdrop(of: artwork))
    }

    var body: some View {
        let images = ArtworkImages.shared
        ZStack {
            if let preview = images.cachedThumbnail(of: artwork) ?? images.preview(of: artwork) {
                fill(preview)
            }
            if let image { fill(image).transition(.opacity) }
        }
        .task {
            guard image == nil else { return }
            let loaded = size == .thumbnail ? await images.thumbnail(of: artwork) : await images.backdrop(of: artwork)
            withAnimation(.easeOut(duration: 0.3)) { image = loaded }
        }
    }

    private func fill(_ image: CGImage) -> some View {
        Color.clear.overlay { Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill() }
    }
}
