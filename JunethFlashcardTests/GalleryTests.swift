import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import JunethFlashcard

/// Stands in for the museum's servers.
private actor Museum {
    private(set) var requests: [URLRequest] = []
    private let respond: @Sendable (URL) -> (Int, Data)

    init(respond: @escaping @Sendable (URL) -> (Int, Data)) { self.respond = respond }

    nonisolated var api: ArtInstituteAPI {
        ArtInstituteAPI { request in try await self.answer(request) }
    }

    private func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        let url = try #require(request.url)
        let (code, data) = respond(url)
        return (data, HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!)
    }
}

private nonisolated func parameter(_ name: String, in url: URL?) -> String? {
    url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?.first { $0.name == name }?.value
}

/// A page of two paintings numbered after the page, the second without a scan.
private nonisolated func results(for url: URL, totalPages: Int = 2) -> Data {
    let page = Int(parameter("page", in: url) ?? "") ?? 0
    return Data("""
    {"pagination": {"total_pages": \(totalPages)}, "data": [
        {"id": \(page), "title": "Painting \(page)", "artist_title": "Claude Monet", "date_display": "1877",
         "image_id": "scan-\(page)", "thumbnail": {"lqip": "data:image/gif;base64,AAAA", "width": 6786}},
        {"id": \(page + 100), "title": "Unscanned", "artist_title": null, "image_id": null, "thumbnail": null}
    ]}
    """.utf8)
}

@MainActor
struct GalleryTests {
    private let artwork = Artwork(id: 16571, imageID: "0f1cc0e0", title: "Arrival of the Normandy Train", artistTitle: "Claude Monet", lqip: "data:image/gif;base64,AAAA")

    // MARK: API

    @Test func searchAsksForPublicDomainPaintingsThatMatch() async throws {
        let museum = Museum { (200, results(for: $0)) }
        let page = try await museum.api.paintings(matching: "trains & boats", page: 1)
        #expect(page.artworks.map(\.imageID) == ["scan-1"])
        #expect(page.artworks.first?.artist == "Claude Monet")
        #expect(page.next == 2)

        let request = try #require(await museum.requests.first)
        #expect(request.value(forHTTPHeaderField: "AIC-User-Agent") == "FlashcardApp (contact@example.com)")
        #expect(request.url?.host() == "api.artic.edu")
        #expect(parameter("q", in: request.url) == "trains & boats")
        #expect(parameter("query[bool][must][0][term][is_public_domain]", in: request.url) == "true")
        #expect(parameter("query[bool][must][2][multi_match][query]", in: request.url) == "trains & boats")
        #expect(parameter("limit", in: request.url) == "30")
    }

    @Test func anEmptySearchLeavesOutTheText() async throws {
        let museum = Museum { (200, results(for: $0)) }
        _ = try await museum.api.paintings(matching: "", page: 1)
        #expect(await museum.requests.first?.url?.query()?.contains("multi_match") == false)
    }

    /// The API answers with an error past its thousandth result.
    @Test func pagingStopsAtTheLimit() async throws {
        let api = Museum { (200, results(for: $0, totalPages: 68)) }.api
        #expect(try await api.paintings(matching: "", page: 32).next == 33)
        #expect(try await api.paintings(matching: "", page: 33).next == nil)
    }

    @Test func backdropFallsBackToSmallerSizes() async throws {
        let museum = Museum { $0.path().contains("/1686,/") ? (200, Data("scan".utf8)) : (403, Data()) }
        #expect(try await museum.api.backdrop(of: artwork) == Data("scan".utf8))
        #expect(await museum.requests.map { $0.url?.absoluteString } == [3840, 2560, 1686].map {
            "https://www.artic.edu/iiif/2/0f1cc0e0/full/\($0),/0/default.jpg"
        })
        #expect(await museum.requests.allSatisfy { $0.value(forHTTPHeaderField: "AIC-User-Agent") != nil })

        let closed = Museum { _ in (403, Data()) }
        await #expect(throws: ArtInstituteAPI.BadStatus.self) { try await closed.api.backdrop(of: artwork) }
        #expect(await closed.requests.count == 4)
    }

    // MARK: Search

    @Test func searchAddsPagesUntilTheLast() async {
        let search = PaintingSearch(api: Museum { (200, results(for: $0)) }.api)
        await search.start("")
        #expect(search.artworks.map(\.id) == [1])
        await search.loadMore()
        await search.loadMore()
        #expect(search.artworks.map(\.id) == [1, 2])
        #expect(search.nextPage == nil)
        await search.start("trains")
        #expect(search.artworks.map(\.id) == [1])
        #expect(search.query == "trains")
    }

    @Test func aFailedPageKeepsTheOthersAndCanBeRetried() async {
        let search = PaintingSearch(api: Museum { parameter("page", in: $0) == "2" ? (500, Data()) : (200, results(for: $0)) }.api)
        await search.start("")
        await search.loadMore()
        #expect(search.didFail)
        #expect(!search.isLoading)
        #expect(search.artworks.map(\.id) == [1])
        #expect(search.nextPage == 2)
    }

    // MARK: Images

    @Test func backdropIsDownloadedOnceAndReadFromDiskAfterwards() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let scan = try Self.jpeg()
        let museum = Museum { _ in (200, scan) }
        let images = ArtworkImages(api: museum.api, folder: folder)
        async let first = images.backdrop(of: artwork)
        async let second = images.backdrop(of: artwork)
        #expect(await first?.width == 4)
        #expect(await second?.width == 4)
        #expect(await museum.requests.count == 1)

        let offline = ArtworkImages(api: Museum { _ in (500, Data()) }.api, folder: folder)
        #expect(await offline.backdrop(of: artwork)?.width == 4)
    }

    private static func jpeg() throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: 4, height: 3, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    // MARK: Saving

    /// Libraries saved before artworks could be picked hold only a painting's name.
    @Test func bundledPaintingsAreStillStoredByName() throws {
        let names = Data(#"["AlpineDawn","CoastalCliffs"]"#.utf8)
        let paintings = try JSONDecoder().decode([Painting].self, from: names)
        #expect(paintings == [.bundled(.alpineDawn), .bundled(.coastalCliffs)])
        #expect(try JSONEncoder().encode(paintings) == names)
    }

    @Test func pickedPaintingSurvivesARelaunchAndCanBeReset() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "library.json")
        let store = LibraryStore(fileURL: url)
        let before = store.decks.map(\.painting)
        store.setPainting(.artwork(artwork), forDeck: store.decks[1].id)

        let relaunched = LibraryStore(fileURL: url)
        #expect(relaunched.decks[1].painting == .artwork(artwork))
        #expect(relaunched.decks[0].painting == before[0])
        for deck in relaunched.decks { relaunched.setPainting(nil, forDeck: deck.id) }
        #expect(relaunched.decks.map(\.painting) == before)
    }
}
