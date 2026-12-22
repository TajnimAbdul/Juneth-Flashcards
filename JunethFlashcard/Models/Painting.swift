import Foundation

/// What a deck's cards reveal as they're learned: a painting that comes with the app, or one from a museum.
nonisolated enum Painting: Hashable, Sendable {
    case bundled(BundledPainting)
    case artwork(Artwork)

    /// The painting a deck has until the learner picks another. Decks take turns.
    static func standard(forDeckAt index: Int) -> Painting {
        .bundled(BundledPainting.allCases[index % BundledPainting.allCases.count])
    }

    var artwork: Artwork? {
        if case .artwork(let artwork) = self { artwork } else { nil }
    }
}

nonisolated enum BundledPainting: String, Codable, CaseIterable, Sendable {
    case alpineDawn = "AlpineDawn"
    case botanicalCourtyard = "BotanicalCourtyard"
    case coastalCliffs = "CoastalCliffs"
    case autumnArchway = "AutumnArchway"

    /// The asset catalog name.
    var assetName: String { rawValue }
}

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

/// A bundled painting is stored as its name, as every painting was before artworks could be picked.
nonisolated extension Painting: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let bundled = try? container.decode(BundledPainting.self) {
            self = .bundled(bundled)
        } else {
            self = .artwork(try container.decode(Artwork.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bundled(let painting): try container.encode(painting)
        case .artwork(let artwork): try container.encode(artwork)
        }
    }
}
