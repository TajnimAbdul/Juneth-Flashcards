import CryptoKit
import Foundation
import ImageIO
import OSLog
import UniformTypeIdentifiers

/// Keeps the images on cards as files in a folder beside the library. A file goes by what's in it and never changes, so
/// old versions of a card and backups can name it without a copy of their own.
final class PictureStore {
    /// `nil` keeps everything in memory.
    let folder: URL?
    private var inMemory: [String: Data] = [:]
    /// Just big enough for a card. The whole image is only loaded to be enlarged.
    private let onCards = NSCache<NSString, CGImage>()
    private let logger = Logger(subsystem: "me.abdul.tajnim.JunethFlashcard", category: "Pictures")

    init(folder: URL?) {
        self.folder = folder
        onCards.totalCostLimit = 200_000_000
    }

    // MARK: Adding

    /// Keeps an image from the pasteboard. `nil` if it can't be read or saved.
    func add(_ data: Data) -> Picture? {
        guard let image = PictureFile(data) else { return nil }
        let picture = Picture(file: image.name, width: image.width, height: image.height)
        guard let folder else {
            inMemory[picture.file] = image.data
            return picture
        }
        let file = folder.appending(path: picture.file), files = FileManager.default
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            if files.fileExists(atPath: file.path) {
                // Nothing may have named it for a while. This starts its time over.
                try files.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
            } else {
                try image.data.write(to: file, options: .atomic)
            }
            return picture
        } catch {
            logger.error("Could not save an image: \(error.localizedDescription)")
            return nil
        }
    }

    /// Brings in the images that came along with a backup.
    func takeIn(_ other: URL) throws {
        if let folder { try Self.copyMissing(from: other, to: folder) }
    }

    /// Copies the images that aren't in a folder yet. Each gets its name once it's whole.
    nonisolated static func copyMissing(from old: URL, to new: URL) throws {
        let files = FileManager.default
        let names = ((try? files.contentsOfDirectory(atPath: old.path)) ?? []).filter(Picture.isFile)
        guard !names.isEmpty else { return }
        try files.createDirectory(at: new, withIntermediateDirectories: true)
        let present = Set(try files.contentsOfDirectory(atPath: new.path))
        for name in names where !present.contains(name) {
            let unfinished = new.appending(path: "\(name).unfinished")
            try? files.removeItem(at: unfinished)
            try files.copyItem(at: old.appending(path: name), to: unfinished)
            try files.moveItem(at: unfinished, to: new.appending(path: name))
        }
    }

    // MARK: Showing

    func data(of picture: Picture) -> Data? {
        folder.map { try? Data(contentsOf: $0.appending(path: picture.file)) } ?? inMemory[picture.file]
    }

    /// An image small enough to send to the tutor, and what kind it is.
    /// - Parameter takesHEIC: Gemini does, and Claude doesn't.
    func toSend(_ file: String, takesHEIC: Bool = true) -> (data: Data, type: String)? {
        guard let data = data(of: Picture(file: file, width: 0, height: 0)) else { return nil }
        var types = ["png": "image/png", "jpg": "image/jpeg", "webp": "image/webp"]
        if takesHEIC { types["heic"] = "image/heic" }
        if data.count <= Self.largestSent, let type = types[(file as NSString).pathExtension] { return (data, type) }
        return PictureFile.jpeg(data, longest: 1600).map { ($0, "image/jpeg") }
    }

    private static let largestSent = 1_500_000

    func cached(_ picture: Picture) -> CGImage? { onCards.object(forKey: picture.file as NSString) }

    /// The image at the size it's needed on a card. `nil` if its file is gone.
    func load(_ picture: Picture) async -> CGImage? {
        if let image = cached(picture) { return image }
        guard let image = await Self.decode(inMemory[picture.file], folder?.appending(path: picture.file), width: Self.cardWidth) else { return nil }
        onCards.setObject(image, forKey: picture.file as NSString, cost: image.bytesPerRow * image.height)
        return image
    }

    func loadWhole(_ picture: Picture) async -> CGImage? {
        await Self.decode(inMemory[picture.file], folder?.appending(path: picture.file), width: nil)
    }

    /// The text column of a card, at two pixels a point.
    private static let cardWidth = Int(2 * (StudyView.cardWidth - 2 * Spacing.card))

    @concurrent private nonisolated static func decode(_ data: Data?, _ file: URL?, width: Int?) async -> CGImage? {
        guard let data = data ?? file.flatMap({ try? Data(contentsOf: $0) }) else { return nil }
        return PictureFile.image(data, width: width)
    }

    // MARK: Tidying up

    /// Deletes the images that nothing names any more: not the library, an old version of a card or a backup. Those added
    /// lately stay, as a card that's still being written may be about to name them.
    ///
    /// - Parameter library: The folder that all of those are in.
    nonisolated static func tidyUp(_ folder: URL, namedIn library: URL, olderThan age: TimeInterval = 86_400) {
        let files = FileManager.default
        func isOld(_ file: URL) -> Bool {
            guard let date = (try? files.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date else { return false }
            return Date.now.timeIntervalSince(date) >= age
        }
        var unnamed = Set(((try? files.contentsOfDirectory(atPath: folder.path)) ?? []).filter { Picture.isFile($0) && isOld(folder.appending(path: $0)) })
        guard !unnamed.isEmpty, let all = files.enumerator(at: library, includingPropertiesForKeys: nil, errorHandler: { _, _ in false }) else { return }
        while let file = all.nextObject() as? URL {
            if file.standardizedFileURL == folder.standardizedFileURL { all.skipDescendants() }
            guard file.pathExtension == "json" else { continue }
            // One that can't be read may name any of them.
            guard let json = try? Data(contentsOf: file) else { return }
            unnamed.subtract(Picture.files(namedIn: json))
            if unnamed.isEmpty { return }
        }
        for name in unnamed where isOld(folder.appending(path: name)) { try? files.removeItem(at: folder.appending(path: name)) }
    }
}

/// An image as it's saved: as it came if it can be, or else made smaller or into another format.
nonisolated struct PictureFile {
    let data: Data
    let name: String
    let width: Int
    let height: Int

    /// The most pixels along its longer side.
    static let longest = 3000
    private static let largestPNG = 4_000_000
    private static let kept: [UTType: String] = [.png: "png", .jpeg: "jpg", .heic: "heic", .gif: "gif", .webP: "webp"]

    init?(_ original: Data) {
        guard let source = CGImageSourceCreateWithData(original as CFData, nil),
              let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        // A photo can be saved on its side, with a note to turn it.
        let isUpright = (properties[kCGImagePropertyOrientation] as? Int ?? 1) == 1
        if let ending = Self.kept[type], isUpright, max(width, height) <= Self.longest {
            self.init(data: original, ending: ending, width: width, height: height)
            return
        }
        guard let image = Self.image(source, longest: min(Self.longest, max(width, height))) else { return nil }
        let isPhoto = type == .jpeg || type == .heic
        if !isPhoto, let png = Self.encode(image, as: .png), png.count <= Self.largestPNG || Self.hasClearParts(image) {
            self.init(data: png, ending: "png", width: image.width, height: image.height)
        } else if let jpeg = Self.encode(image, as: .jpeg) {
            self.init(data: jpeg, ending: "jpg", width: image.width, height: image.height)
        } else {
            return nil
        }
    }

    private init(data: Data, ending: String, width: Int, height: Int) {
        self.data = data
        name = SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined() + ".\(ending)"
        (self.width, self.height) = (width, height)
    }

    /// A smaller copy, for sending.
    static func jpeg(_ data: Data, longest: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return image(source, longest: longest).flatMap { encode($0, as: .jpeg) }
    }

    private static func encode(_ image: CGImage, as type: UTType) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    private static func hasClearParts(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    // MARK: Reading

    /// Decodes in full, rather than when it's first drawn.
    ///
    /// - Parameter width: How many pixels across are enough. `nil` for all of them.
    static func image(_ data: Data, width enough: Int?) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let longest = max(width, height)
        return image(source, longest: enough.map { min(longest, longest * $0 / max(1, width)) } ?? longest)
    }

    private static func image(_ source: CGImageSource, longest: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, longest)
        ] as CFDictionary)
    }
}
