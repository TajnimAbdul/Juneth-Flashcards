import Foundation

/// How many cards that have never been rated today's review can bring up.
nonisolated enum NewCardLimit: Hashable, Sendable {
    case cards(Int)
    case unlimited

    static let standard = NewCardLimit.cards(20)
    static let choices = [0, 5, 10, 15, 20, 30, 40, 50].map(NewCardLimit.cards) + [.unlimited]

    var name: String {
        switch self {
        case .cards(0): "None"
        case .cards(let count): "\(count)"
        case .unlimited: "No limit"
        }
    }

    /// How many more can come up on a day when some have been started already.
    func left(afterStarting count: Int) -> Int {
        switch self {
        case .cards(let limit): max(0, limit - count)
        case .unlimited: .max
        }
    }
}

/// Saved as a number, or as "unlimited". That isn't left out or null, as a library without a limit gets the standard one.
nonisolated extension NewCardLimit: Codable {
    init(from decoder: Decoder) throws {
        let count = try? decoder.singleValueContainer().decode(Int.self)
        self = count.map(NewCardLimit.cards) ?? .unlimited
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .cards(let count): try container.encode(count)
        case .unlimited: try container.encode("unlimited")
        }
    }
}
