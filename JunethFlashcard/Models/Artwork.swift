import Foundation

/// A public-domain painting from the Art Institute of Chicago.
nonisolated struct Artwork: Codable, Identifiable, Hashable, Sendable {
    var id: Int
    /// Names the scan on the museum's image server.
    var imageID: String
    var title: String
    var artistTitle: String?
    var date: String?
    /// A tiny preview as a `data:` URL, shown until the scan has loaded.
    var lqip: String?

    var artist: String { artistTitle ?? "Unknown Artist" }
    var credit: String { "\(title) — \(artist)" }
}
