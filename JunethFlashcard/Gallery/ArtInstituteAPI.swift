import Foundation

/// The Art Institute of Chicago's public API and image server. Neither needs a key.
nonisolated struct ArtInstituteAPI: Sendable {
    struct Page: Sendable {
        var artworks: [Artwork]
        /// `nil` on the last page.
        var next: Int?
    }

    struct BadStatus: Error { let code: Int }

    /// Replaced in tests.
    var send: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }

    private static let searchURL = URL(string: "https://api.artic.edu/api/v1/artworks/search")!
    private static let imageURL = URL(string: "https://www.artic.edu/iiif/2")!
    /// The museum asks apps to say who they are. Its image server turns away requests that don't.
    private static let userAgent = "FlashcardApp (junethcards.numbly096@passinbox.com)"
    private static let pageSize = 30
    /// The API refuses to page past this many results.
    private static let maximumResults = 1000
    private static let thumbnailWidth = 400
    /// Widest first. The server refuses widths it doesn't allow, which are currently those above 1686.
    private static let backdropWidths = [3840, 2560, 1686, 843]

    // MARK: Search

    /// Public-domain paintings that match the text, or the museum's best known ones when it's empty.
    func paintings(matching text: String, page: Int) async throws -> Page {
        let data = try await data(from: Self.searchURL.appending(queryItems: Self.query(text, page: page)))
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(SearchResponse.self, from: data)
        let lastPage = min(response.pagination.totalPages, Self.maximumResults / Self.pageSize)
        return Page(artworks: response.data.compactMap(\.artwork), next: page < lastPage ? page + 1 : nil)
    }

    private static func query(_ text: String, page: Int) -> [URLQueryItem] {
        // The painting filter goes by artwork type, as many paintings have a narrower classification,
        // such as "oil on canvas".
        var items = [
            URLQueryItem(name: "query[bool][must][0][term][is_public_domain]", value: "true"),
            URLQueryItem(name: "query[bool][must][1][term][artwork_type_title.keyword]", value: "Painting"),
            URLQueryItem(name: "fields", value: "id,title,artist_title,date_display,image_id,thumbnail,subject_titles"),
            URLQueryItem(name: "limit", value: String(pageSize)),
            URLQueryItem(name: "page", value: String(page)),
        ]
        guard !text.isEmpty else { return items }

        // Next to a filter, `q` only sorts the results. The match is what leaves out paintings without the words.
        let match = "query[bool][must][2][multi_match]"
        // Descriptions are left out. They're long enough to match on anything: "trains" finds every artist who
        // trained somewhere.
        let fields = ["title^3", "artist_title^3", "subject_titles^3", "term_titles^2", "thumbnail.alt_text"]
        items += [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "\(match)[query]", value: text),
            URLQueryItem(name: "\(match)[type]", value: "cross_fields"),
            URLQueryItem(name: "\(match)[operator]", value: "and"),
        ]
        items += fields.enumerated().map { URLQueryItem(name: "\(match)[fields][\($0.offset)]", value: $0.element) }
        return items
    }

    private struct SearchResponse: Decodable {
        struct Pagination: Decodable { let totalPages: Int }
        struct Thumbnail: Decodable { let lqip: String? }
        struct Item: Decodable {
            let id: Int
            let title: String?
            let artistTitle: String?
            let dateDisplay: String?
            let imageId: String?
            let thumbnail: Thumbnail?

            /// `nil` for a painting that hasn't been photographed.
            var artwork: Artwork? {
                imageId.map {
                    Artwork(id: id, imageID: $0, title: title ?? "Untitled", artistTitle: artistTitle, date: dateDisplay, lqip: thumbnail?.lqip)
                }
            }
        }

        let pagination: Pagination
        let data: [Item]
    }

    // MARK: Images

    func thumbnail(of artwork: Artwork) async throws -> Data {
        try await data(from: Self.imageURL(artwork, width: Self.thumbnailWidth))
    }

    /// The largest scan the server will give out.
    func backdrop(of artwork: Artwork) async throws -> Data {
        var refusal = BadStatus(code: 404)
        for width in Self.backdropWidths {
            do {
                return try await data(from: Self.imageURL(artwork, width: width))
            } catch let error as BadStatus {
                refusal = error
            }
        }
        throw refusal
    }

    private static func imageURL(_ artwork: Artwork, width: Int) -> URL {
        imageURL.appending(path: "\(artwork.imageID)/full/\(width),/0/default.jpg")
    }

    private func data(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "AIC-User-Agent")
        let (data, response) = try await send(request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard 200..<300 ~= code else { throw BadStatus(code: code) }
        return data
    }
}
