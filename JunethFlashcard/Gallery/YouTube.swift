import Foundation
import ImageIO
import SwiftUI

extension EnvironmentValues {
    /// Where the title and picture of a video come from. Without it, a video says only that it's one.
    @Entry var youTube: YouTube?
}

/// Loads what's shown of a video before it's played, and keeps it on disk, so it's there without a connection.
final class YouTube {
    static let shared = YouTube(folder: URL.cachesDirectory.appending(path: "YouTube"))

    nonisolated struct Details: Codable, Hashable, Sendable {
        let title: String
        let channel: String

        private enum CodingKeys: String, CodingKey { case title, channel = "author_name" }
    }

    private let folder: URL
    private let posters = NSCache<NSString, CGImage>()
    private var details: [String: Details] = [:]

    init(folder: URL) {
        self.folder = folder
        posters.totalCostLimit = 60_000_000
    }

    func cachedPoster(of video: Video) -> CGImage? { posters.object(forKey: video.id as NSString) }
    func cachedDetails(of video: Video) -> Details? { details[video.id] }

    func details(of video: Video) async -> Details? {
        if let known = details[video.id] { return known }
        var address = URLComponents(string: "https://www.youtube.com/oembed")!
        address.queryItems = [URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=\(video.id)"), URLQueryItem(name: "format", value: "json")]
        guard let data = await Self.load([address.url!], keepingIn: folder.appending(path: "\(video.id).json"), if: { (try? JSONDecoder().decode(Details.self, from: $0)) != nil }),
              let found = try? JSONDecoder().decode(Details.self, from: data) else { return nil }
        details[video.id] = found
        return found
    }

    func poster(of video: Video) async -> CGImage? {
        if let known = cachedPoster(of: video) { return known }
        // Not every video has the big one.
        let addresses = ["maxresdefault", "hqdefault"].map { URL(string: "https://i.ytimg.com/vi/\(video.id)/\($0).jpg")! }
        guard let image = await Self.image(addresses, keepingIn: folder.appending(path: "\(video.id).jpg")) else { return nil }
        posters.setObject(image, forKey: video.id as NSString, cost: image.bytesPerRow * image.height)
        return image
    }

    @concurrent private nonisolated static func image(_ addresses: [URL], keepingIn file: URL) async -> CGImage? {
        await load(addresses, keepingIn: file) { PictureFile.image($0, width: nil) != nil }.flatMap { PictureFile.image($0, width: nil) }
    }

    /// The first address that answers with something of use.
    @concurrent private nonisolated static func load(_ addresses: [URL], keepingIn file: URL, if isUseful: @Sendable (Data) -> Bool) async -> Data? {
        if let data = try? Data(contentsOf: file), isUseful(data) { return data }
        for address in addresses {
            guard let (data, response) = try? await URLSession.shared.data(from: address),
                  (response as? HTTPURLResponse)?.statusCode == 200, isUseful(data) else { continue }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return data
        }
        return nil
    }
}
