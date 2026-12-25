import Foundation
import Testing
@testable import JunethFlashcard

/// The expected numbers are from the tests of ts-fsrs, the official TypeScript version, which took them from
/// fsrs-rs and srs-benchmark. Those work in 32 bits, so the last digits differ.
@MainActor
struct FSRSTests {
    private typealias Step = (days: Double, rating: Rating, stability: Double, fast: Double, difficulty: Double)

    private func isClose(_ value: Double, _ expected: Double, within share: Double = 1e-4) -> Bool {
        abs(value - expected) <= max(1e-7, abs(expected) * share)
    }

    private func check(_ steps: [Step]) {
        var memory: Memory?
        for step in steps {
            let next = FSRS.memory(after: step.rating, days: step.days, from: memory)
            #expect(isClose(next.stability, step.stability), "\(next)")
            #expect(isClose(next.fastStability, step.fast), "\(next)")
            #expect(isClose(next.difficulty, step.difficulty), "\(next)")
            memory = next
        }
    }

    @Test func followsACardThatWasForgottenOnce() {
        check([
            (0, .again, 0.1104, 0.08832, 6.1686),
            (0, .good, 0.11041191, 0.08832, 6.109214),
            (1, .good, 0.91686124, 44.444206, 6.0504217),
            (3, .good, 3.5337858, 193.5973, 5.9922175),
            (8, .good, 10.186002, 407.62646, 5.934595),
            (21, .good, 25.985723, 700.5589, 5.877549)
        ])
    }

    @Test func followsACardRepeatedWithinMinutes() {
        check([
            (0, .again, 0.1104, 0.08832, 6.1686),
            (0.99791664, .again, 0.06706447, 0.016565936, 8.047908),
            (0.82361114, .again, 0.04536918, 0.0034119464, 8.764432),
            (1.0388889, .again, 0.0329967, 0.00074974925, 9.098293),
            (0.0013888889, .good, 0.14780034, 2.8802187, 9.009611),
            (0.0020833334, .good, 0.24254547, 7.019944, 8.921815),
            (0.0020833334, .good, 0.3307042, 10.166433, 8.834897),
            (0.0027777778, .good, 0.4365655, 13.619719, 8.748848)
        ])
    }

    @Test func followsEveryRating() {
        check([
            (0, .easy, 11.7841, 9.427279, 1),
            (0.001, .hard, 12.22947, 13.9512825, 4.636193),
            (0.25, .again, 2.6588404, 0.3485167, 9.259369),
            (0, .good, 2.6589437, 0.3485167, 9.169076),
            (1.5, .easy, 5.028668, 25.826185, 8.743264),
            (2.75, .hard, 7.37282, 65.00047, 9.166955),
            (100.5, .again, 2.3163264, 0.89478546, 9.615685)
        ])
    }

    @Test func predictsRecall() {
        let memory = Memory(stability: 10, fastStability: 8, difficulty: 5)
        #expect(isClose(FSRS.recall(after: 0, of: memory), 0.99999))
        #expect(isClose(FSRS.recall(after: 0.5, of: memory), 0.96410644))
        #expect(isClose(FSRS.recall(after: 21, of: memory), 0.8774615))
    }

    @Test func aCardIsDueWhenItsRecallHasDroppedEnough() {
        let expected: [(Rating, Double)] = [(.again, 3.8275626e-5), (.hard, 0.5974598), (.good, 4.7777247), (.easy, 53.869392)]
        for (rating, days) in expected {
            let memory = FSRS.memory(after: rating, days: 0, from: nil)
            #expect(isClose(FSRS.interval(for: memory), days, within: 2e-3))
        }
        // No card is put off for longer than a century.
        #expect(FSRS.interval(for: Memory(stability: 36_500, fastStability: 78, difficulty: 1)) == 36_500)
    }

    @Test func masteryGoesByStability() {
        #expect([0, 0.9, 1, 3.9, 11, 29, 30, 5_000].map { Mastery(stability: $0).level } == [0, 0, 1, 2, 4, 6, 7, 7])
        #expect(Mastery(level: -1).level == 0)
        #expect(Mastery(level: 9).level == 7)
        #expect(Mastery(level: 2).progress == 0.32)
    }

    @Test func forgettingAKnownCardHidesOnlySomeOfItsPainting() {
        var memory: Memory?
        var levels: [Int] = []
        for (days, rating) in [(0, .good), (5, .good), (27, .good), (93, .good), (295, .again)] as [(Double, Rating)] {
            let next = FSRS.memory(after: rating, days: days, from: memory)
            levels.append(Mastery(stability: next.stability).level)
            memory = next
        }
        #expect(levels == [2, 4, 7, 7, 4])
    }

    /// A card from before FSRS mustn't lose any of its painting to the switch when it's still remembered.
    @Test func oldMasteryIsNotLostToTheSwitch() {
        #expect(Mastery(level: 0).memory == nil)
        for level in 1...7 {
            let memory = FSRS.memory(after: .good, days: 1, from: Mastery(level: level).memory)
            #expect(Mastery(stability: memory.stability).level >= level)
        }
    }
}
