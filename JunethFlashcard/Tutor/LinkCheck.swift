import Foundation

/// Takes out links that the tutor may have made up, as a model can write one that looks right and leads nowhere.
nonisolated enum LinkCheck {
    static let gone = "(this video isn't there)"

    /// Keeps the links that are known to be real: those from a Google search, and those the learner or a card gave. YouTube
    /// is asked about its own. Any other loses its address and stays as words, without being opened: a page could be made
    /// to take along what's on the learner's cards.
    ///
    /// - Parameter isGrounded: Whether the answer comes from a Google search.
    static func clean(_ markdown: String, isGrounded: Bool, known: String, videoExists: (Video) async -> Bool) async -> String {
        var result = "", rest = Substring(markdown)
        while let match = rest.firstMatch(of: /\[([^\]\n]*)\]\((https?:\/\/[^)\s]+)\)|https?:\/\/[^\s<>")\]]+/) {
            result += rest[..<match.range.lowerBound]
            let label = match.1.map(String.init), whole = String(match.0)
            var address = match.2.map(String.init) ?? whole
            var tail = ""
            while label == nil, let last = address.last, ".,;:!?*_".contains(last) { tail = String(last) + tail; address.removeLast() }
            if let video = Video(link: address) {
                let isThere = known.contains(video.id) ? true : await videoExists(video)
                result += isThere ? whole : "\(label.map { "\($0) " } ?? "")\(gone)\(tail)"
            } else if isGrounded || known.contains(address) {
                result += whole
            } else {
                // Only the site's name, so it's still known what was meant.
                result += (label ?? URL(string: address)?.host() ?? "") + tail
            }
            rest = rest[match.range.upperBound...]
        }
        return result + rest
    }

    /// The YouTube videos that a message links to, once each.
    static func videos(in text: String) -> [Video] {
        var seen: Set<String> = []
        return text.split(whereSeparator: \.isWhitespace)
            .compactMap { Video(link: $0.trimmingCharacters(in: CharacterSet(charactersIn: "()<>[],.;\"'"))) }
            .filter { seen.insert($0.id).inserted }
    }
}
