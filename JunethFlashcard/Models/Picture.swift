import Foundation

/// An image on a card. The image itself is a file kept by `PictureStore`.
nonisolated struct Picture: Codable, Hashable, Sendable {
    /// How it sits on the card.
    enum Size: String, Codable, CaseIterable, Identifiable, Sendable {
        /// Cropped to a band twice as wide as it's tall.
        case fill
        /// The whole image, no taller than that band.
        case fit
        /// The whole image, as wide as the card.
        case large

        var id: Self { self }
        var name: String { rawValue.capitalized }
    }

    /// The file's name, which goes by what's in it. So it never changes, and the same image is only kept once.
    var file: String
    /// In pixels.
    var width: Int
    var height: Int
    var size = Size.fit

    /// How big it's drawn on a page this wide.
    func frame(in width: CGFloat) -> CGSize {
        let image = CGSize(width: max(1, self.width), height: max(1, self.height)), band = width / 2
        switch size {
        case .fill: return CGSize(width: width, height: band)
        case .fit:
            // A small one isn't blown up.
            let scale = min(1, width / image.width, band / image.height)
            return CGSize(width: image.width * scale, height: image.height * scale)
        case .large: return CGSize(width: width, height: width * image.height / image.width)
        }
    }

    /// Every file named in some saved JSON.
    static func files(namedIn json: Data) -> Set<String> {
        Set(String(decoding: json, as: UTF8.self).matches(of: /[0-9a-f]{32}\.[a-z]{3,4}/).map { String($0.output) })
    }

    static func isFile(_ name: String) -> Bool { name.wholeMatch(of: /[0-9a-f]{32}\.[a-z]{3,4}/) != nil }
}

/// A YouTube video on a card.
nonisolated struct Video: Codable, Hashable, Sendable {
    let id: String
    /// How many seconds in it starts, if the link said.
    var start: Int?

    /// `nil` unless the text is a link to a video and nothing else.
    init?(link: String) {
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.contains(where: \.isWhitespace),
              let parts = URLComponents(string: link.contains("://") ? link : "https://" + link),
              ["http", "https"].contains(parts.scheme?.lowercased()), let host = parts.host?.lowercased() else { return nil }
        let path = parts.path.split(separator: "/").map(String.init)
        func item(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        let id: String? = switch host {
        case "youtu.be", "www.youtu.be": path.first
        case "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtube-nocookie.com", "www.youtube-nocookie.com":
            if path.first == "watch" { item("v") }
            else if let first = path.first, ["shorts", "embed", "live", "v"].contains(first), path.count > 1 { path[1] }
            else { nil }
        default: nil
        }
        guard let id, id.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil else { return nil }
        self.id = id
        start = (item("t") ?? item("start")).flatMap(Self.seconds)
    }

    /// Reads "90", "90s" and "1h2m3s".
    private static func seconds(_ text: String) -> Int? {
        guard let match = text.wholeMatch(of: /(?:(\d{1,3})h)?(?:(\d{1,4})m)?(?:(\d{1,6})s?)?/) else { return nil }
        let (_, hours, minutes, seconds) = match.output
        let total = [hours, minutes, seconds].reduce(0) { $0 * 60 + ($1.flatMap { Int($0) } ?? 0) }
        return total > 0 ? total : nil
    }

    var link: URL {
        var parts = URLComponents(string: "https://www.youtube.com/watch")!
        parts.queryItems = [URLQueryItem(name: "v", value: id)] + (start.map { [URLQueryItem(name: "t", value: "\($0)s")] } ?? [])
        return parts.url!
    }
}
