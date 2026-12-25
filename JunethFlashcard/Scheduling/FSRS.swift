import Foundation

/// How well the learner answered. FSRS numbers these 1 to 4.
nonisolated enum Rating: Int, Codable, CaseIterable, Identifiable, Sendable {
    case again = 1, hard, good, easy

    var id: Self { self }

    var label: String {
        switch self {
        case .again: "Again"
        case .hard: "Hard"
        case .good: "Good"
        case .easy: "Easy"
        }
    }
}

/// One answer. FSRS needs the whole list to learn how a particular learner forgets, so every one is kept.
nonisolated struct Review: Codable, Hashable, Sendable {
    var date: Date
    var rating: Rating
}

/// What FSRS knows about a card: two strengths of memory, in days, and how hard the card is, from 1 to 10.
nonisolated struct Memory: Codable, Hashable, Sendable {
    /// The lasting memory.
    var stability: Double
    /// The one that comes from repeating a card within a day or so.
    var fastStability: Double
    var difficulty: Double
}

/// The Free Spaced Repetition Scheduler, version 7, with its standard weights. It predicts how likely a card is to
/// be remembered after any length of time, and so when that will have dropped to `desiredRecall`.
///
/// Ported from `model_v7.rs` in https://github.com/open-spaced-repetition/fsrs-rs, whose licence is in
/// `FSRS-LICENSE.txt`. The names follow it, and `w` keeps its numbering, so the two can be compared.
nonisolated enum FSRS {
    /// The chance of remembering a card when it comes back.
    static let desiredRecall = 0.9

    private static let w = [
        0.1104, 2.2395, 3.9221, 11.7841, 6.1686, 0.6457, 3.6807, 1.9795, 0.0, 1.3826, 0.7024, 0.5999,
        0.8146, 0.6398, 1.0, 1.3207, 0.6707, 3.8668, 0.4416, 0.0934, 1.8631, 0.6162, 1.0869, 0.1567,
        0.0801, 0.2421, 0.9464, 0.1433, 0.7145, 0.0, 0.5667, 0.3734, 0.5333, 0.3048
    ]
    private static let stabilities = 0.0001...36_500.0
    private static let difficulties = 1.0...10.0
    /// Where the weights for each kind of stability start.
    private static let slowWeights = 7, fastWeights = 15

    /// The memory of a card after a rating, `days` after the last one. `nil` is a card that has never been reviewed.
    static func memory(after rating: Rating, days: Double, from memory: Memory?) -> Memory {
        guard let memory else {
            let stability = w[rating.rawValue - 1]
            return Memory(
                stability: stability,
                fastStability: stability * 0.8,
                difficulty: firstDifficulty(rating).clamped(to: difficulties)
            )
        }
        let days = max(0, days)
        let recall = recall(after: days, of: memory)
        let slow = stability(memory.stability, memory.difficulty, recall, rating, slowWeights)
        var fast = stability(
            memory.fastStability, memory.difficulty, fastRecall(days, memory.fastStability), rating, fastWeights
        )
        if rating == .again { fast = min(fast, slow * 0.8) }
        return Memory(
            stability: slow,
            fastStability: fast.clamped(to: stabilities),
            difficulty: difficulty(memory.difficulty, recall, rating)
        )
    }

    /// The chance of remembering a card, from 0 to 1.
    static func recall(after days: Double, of memory: Memory) -> Double {
        let days = max(0, days)
        let (slow, fast, hardness) = (memory.stability, memory.fastStability, memory.difficulty - 5)

        let decay = -w[24]
        let factor = pow(w[26], 1 / decay) - 1
        let slowRecall = pow(1 + factor * exp(hardness * (w[32] - 0.3)) * days / slow, decay)

        let fastShare = w[27] * pow(fast, -w[29])
        let slowShare = w[28] * pow(slow, w[30]) * exp(hardness * (w[31] - 0.5))
        let recall = (fastShare * fastRecall(days, fast) + slowShare * slowRecall) / (fastShare + slowShare)
        return recall * (1 - 2e-5) + 1e-5
    }

    /// How many days until the chance of remembering a card drops to `target`. Can be a small part of one.
    static func interval(for memory: Memory, target: Double = desiredRecall) -> Double {
        var low = 0.0
        var high = max(1, memory.stability, memory.fastStability)
        while high < stabilities.upperBound, recall(after: high, of: memory) > target {
            high = min(stabilities.upperBound, high * 2)
        }
        for _ in 0..<60 {
            let middle = (low + high) / 2
            if recall(after: middle, of: memory) > target { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }

    private static func fastRecall(_ days: Double, _ stability: Double) -> Double {
        let decay = -(w[23] * pow(stability, w[33] - 0.3)).clamped(to: 0.01...0.95)
        let factor = exp(min(60, log(w[25]) / decay)) - 1
        return pow(1 + factor * days / stability, decay)
    }

    private static func stability(
        _ last: Double, _ difficulty: Double, _ recall: Double, _ rating: Rating, _ start: Int
    ) -> Double {
        let w = w[start...]
        let forgotten = min(
            last,
            w[start + 3] * (pow(last + 1, w[start + 4]) - 1) * exp((1 - recall) * w[start + 5])
        )
        guard rating != .again else { return forgotten.clamped(to: stabilities) }
        let growth = exp(w[start] - 1.5)
            * (11 - difficulty)
            * pow(last, -w[start + 1])
            * (exp((1 - recall) * w[start + 2]) - 1)
            * (rating == .hard ? w[start + 6] : 1)
            * (rating == .easy ? w[start + 7] : 1)
        return max(forgotten, last * (1 + growth)).clamped(to: stabilities)
    }

    private static func firstDifficulty(_ rating: Rating) -> Double {
        w[4] - exp(w[5] * Double(rating.rawValue - 1)) + 1
    }

    private static func difficulty(_ last: Double, _ recall: Double, _ rating: Rating) -> Double {
        var change = -w[6] * Double(rating.rawValue - 3)
        // Forgetting a card that was likely to be forgotten says less about it.
        if rating == .again { change *= recall + 0.1 }
        let next = last + (10 - last) * change / 9
        return (0.01 * firstDifficulty(.easy) + 0.99 * next).clamped(to: difficulties)
    }
}

private nonisolated extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double { min(range.upperBound, max(range.lowerBound, self)) }
}
