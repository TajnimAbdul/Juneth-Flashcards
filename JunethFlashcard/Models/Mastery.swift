import Foundation

/// How many days a card has been mastered for, from 0 (new) to 7 (fully revealed).
nonisolated struct Mastery: Codable, Hashable, Sendable {
    static let maximumDay = 7
    private static let progressByDay: [Double] = [0, 0.16, 0.32, 0.48, 0.64, 0.78, 0.90, 1]

    let day: Int

    init(day: Int) { self.day = min(Self.maximumDay, max(0, day)) }

    /// How much of the painting is revealed, from 0 to 1.
    var progress: Double { Self.progressByDay[day] }

    func advanced(by days: Int) -> Mastery { Mastery(day: day + days) }

    init(from decoder: Decoder) throws { self.init(day: try decoder.singleValueContainer().decode(Int.self)) }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(day)
    }
}

nonisolated extension Double {
    /// `0.32` becomes `32%`.
    var percentText: String { "\(Int((self * 100).rounded()))%" }
}

nonisolated func counted(_ count: Int, _ noun: String) -> String {
    "\(count) \(noun)\(count == 1 ? "" : "s")"
}
