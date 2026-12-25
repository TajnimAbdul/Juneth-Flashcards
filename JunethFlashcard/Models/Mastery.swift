import Foundation

/// How well a card is known, from 0 (new) to 7 (fully revealed). It goes by the card's lasting memory in FSRS, which
/// falls when the card is forgotten but isn't lost. The time until it's next due would be, for a day or two.
nonisolated struct Mastery: Codable, Hashable, Sendable {
    private static let progressByLevel: [Double] = [0, 0.16, 0.32, 0.48, 0.64, 0.78, 0.90, 1]
    /// The stability, in days, that each level after 0 takes. With Good every time, that's three reviews to the last.
    private static let stabilityByLevel: [Double] = [1, 3, 6, 10, 15, 21, 30]

    let level: Int

    init(level: Int) { self.level = min(Self.stabilityByLevel.count, max(0, level)) }

    init(stability: Double) { level = Self.stabilityByLevel.count { stability >= $0 } }

    /// How much of the painting is revealed, from 0 to 1.
    var progress: Double { Self.progressByLevel[level] }

    /// A guess for a card from before FSRS, when a level was a day in a row of remembering it. `nil` for a new card.
    var memory: Memory? {
        (0..<level).reduce(nil) { memory, _ in FSRS.memory(after: .good, days: 1, from: memory) }
    }

    init(from decoder: Decoder) throws { self.init(level: try decoder.singleValueContainer().decode(Int.self)) }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(level)
    }
}

nonisolated extension Double {
    /// `0.32` becomes `32%`.
    var percentText: String { "\(Int((self * 100).rounded()))%" }
}

nonisolated func counted(_ count: Int, _ noun: String) -> String {
    "\(count) \(noun)\(count == 1 ? "" : "s")"
}
