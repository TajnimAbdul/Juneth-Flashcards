import Foundation
import Observation

/// The painting picker's results, a page at a time.
@Observable
final class PaintingSearch {
    private(set) var artworks: [Artwork] = []
    /// What the results are for. `nil` until the first ones arrive.
    private(set) var query: String?
    /// `nil` when there is nothing more to load.
    private(set) var nextPage: Int?
    private(set) var isLoading = false
    private(set) var didFail = false

    @ObservationIgnored private let api: ArtInstituteAPI
    /// The latest request. The results of any earlier one are dropped.
    @ObservationIgnored private var latest: UUID?

    init(api: ArtInstituteAPI = ArtInstituteAPI()) { self.api = api }

    /// Keeps the old results until the new ones are in.
    func start(_ text: String) async {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query != self.query else { return }
        await load(query, page: 1)
    }

    /// Loads the next page, or the same one again if it failed.
    func loadMore() async {
        guard !isLoading, let query, let nextPage else { return }
        await load(query, page: nextPage)
    }

    private func load(_ query: String, page: Int) async {
        let request = UUID()
        latest = request
        isLoading = true
        didFail = false
        do {
            let result = try await api.paintings(matching: query, page: page)
            guard latest == request else { return }
            show(result.artworks, for: query, page: page)
            nextPage = result.next
        } catch {
            guard latest == request else { return }
            // A cancelled request was replaced by further typing, so there's nothing to report.
            if !Task.isCancelled {
                show([], for: query, page: page)
                nextPage = page
                didFail = true
            }
        }
        isLoading = false
    }

    private func show(_ new: [Artwork], for query: String, page: Int) {
        if page == 1 { artworks = [] }
        // A painting can turn up on two pages if the museum's records change in between.
        let known = Set(artworks.map(\.id))
        artworks += new.filter { !known.contains($0.id) }
        self.query = query
    }
}
