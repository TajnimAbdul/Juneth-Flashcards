import Foundation
import ImageIO

/// Loads artwork images and keeps them. Thumbnails stay in memory. Backdrops are also saved to disk,
/// so a deck's painting is there at the next launch and without a connection.
///
/// `AsyncImage` can't be used, as the museum's image server needs a header on each request.
final class ArtworkImages {
    static let shared = ArtworkImages(folder: URL.cachesDirectory.appending(path: "Paintings"))

    private let api: ArtInstituteAPI
    private let folder: URL
    private let previews = NSCache<NSString, CGImage>()
    private let thumbnails = NSCache<NSString, CGImage>()
    private let backdrops = NSCache<NSString, CGImage>()
    /// Several views ask for a new backdrop at once. They share one download.
    private var loading: [String: Task<CGImage?, Never>] = [:]

    init(api: ArtInstituteAPI = ArtInstituteAPI(), folder: URL) {
        self.api = api
        self.folder = folder
        thumbnails.totalCostLimit = 100_000_000
        backdrops.totalCostLimit = 200_000_000
    }

    // MARK: In memory

    func cachedThumbnail(of artwork: Artwork) -> CGImage? { thumbnails.object(forKey: artwork.imageID as NSString) }
    func cachedBackdrop(of artwork: Artwork) -> CGImage? { backdrops.object(forKey: artwork.imageID as NSString) }

    /// The museum's own preview, only a few pixels wide.
    func preview(of artwork: Artwork) -> CGImage? {
        let key = artwork.imageID as NSString
        if let cached = previews.object(forKey: key) { return cached }
        guard let encoded = artwork.lqip?.split(separator: ",").last,
              let data = Data(base64Encoded: String(encoded)),
              let image = Self.image(from: data) else { return nil }
        previews.setObject(image, forKey: key)
        return image
    }

    // MARK: Loading

    func thumbnail(of artwork: Artwork) async -> CGImage? {
        if let cached = cachedThumbnail(of: artwork) { return cached }
        guard let data = try? await api.thumbnail(of: artwork), let image = await Self.decode(data) else { return nil }
        thumbnails.setObject(image, forKey: artwork.imageID as NSString, cost: image.bytesPerRow * image.height)
        return image
    }

    func backdrop(of artwork: Artwork) async -> CGImage? {
        if let cached = cachedBackdrop(of: artwork) { return cached }
        if let task = loading[artwork.imageID] { return await task.value }
        let task = Task { await loadBackdrop(of: artwork) }
        loading[artwork.imageID] = task
        let image = await task.value
        loading[artwork.imageID] = nil
        return image
    }

    private func loadBackdrop(of artwork: Artwork) async -> CGImage? {
        let file = folder.appending(path: "\(artwork.imageID).jpg")
        var image = await Self.read(file)
        if image == nil, let data = try? await api.backdrop(of: artwork) {
            image = await Self.decode(data, savingTo: file)
        }
        guard let image else { return nil }
        backdrops.setObject(image, forKey: artwork.imageID as NSString, cost: image.bytesPerRow * image.height)
        return image
    }

    // MARK: Off the main thread

    @concurrent private nonisolated static func read(_ file: URL) async -> CGImage? {
        (try? Data(contentsOf: file)).flatMap(image)
    }

    @concurrent private nonisolated static func decode(_ data: Data, savingTo file: URL? = nil) async -> CGImage? {
        guard let image = image(from: data) else { return nil }
        if let file {
            // Without the copy on disk, the painting is downloaded again next time.
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return image
    }

    /// Decodes in full, rather than when the image is first drawn.
    private nonisolated static func image(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
