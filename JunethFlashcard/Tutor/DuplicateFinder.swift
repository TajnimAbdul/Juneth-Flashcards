import Foundation
import FoundationModels

/// Finds cards that ask for the same fact, with the model behind Apple Intelligence. It runs on this Mac and costs
/// nothing. `docs/ai.md` says how well it did, and why turning sentences into numbers didn't work.
nonisolated struct DuplicateFinder: Sendable {
    /// Whether Apple Intelligence can be used.
    var isAvailable: @Sendable () -> Bool
    /// Picks the card in a list that asks the same as another, by its place, if there is one.
    var pick: @Sendable (_ card: String, _ list: [String]) async throws -> Int?
    /// Looks at two cards again, as it often picks one that's only on the same subject.
    var isSame: @Sendable (_ card: String, _ other: String) async throws -> Bool

    /// How many cards it looks through at once. With more, it misses some.
    static let batch = 10
    /// How many of the cards that have words in common with it are compared one by one. `pick` often says that none is the
    /// same when it's given only a few.
    static let near = 3
    private static let longest = 400

    /// What a card says, short enough to look through many.
    static func text(of card: Card) -> String {
        func side(_ blocks: [Block]) -> String { blocks.map(\.text.string).filter { !$0.isEmpty }.joined(separator: " ") }
        return String("\(side(card.front)) \(side(card.back))".prefix(longest))
    }

    /// The first card that says the same.
    /// - Parameters:
    ///   - near: The most alike by their words, in any deck.
    ///   - others: The rest of its deck, which can say the same in quite other words.
    func match(for card: Card, near: [Card] = [], in others: [Card]) async -> Card.ID? {
        let text = Self.text(of: card)
        for other in near {
            if Task.isCancelled { return nil }
            if (try? await isSame(text, Self.text(of: other))) == true { return other.id }
        }
        let others = others.filter { other in !near.contains { $0.id == other.id } }
        for start in stride(from: 0, to: others.count, by: Self.batch) {
            if Task.isCancelled { return nil }
            let batch = Array(others[start..<min(start + Self.batch, others.count)]), list = batch.map(Self.text)
            // One that can't be read doesn't keep the rest from being looked at.
            guard let place = try? await pick(text, list), batch.indices.contains(place), (try? await isSame(text, list[place])) == true else { continue }
            return batch[place].id
        }
        return nil
    }

    // MARK: Apple's model

    @Generable
    struct Pick {
        @Guide(description: "What the new card tests, in a few words") var tests: String
        @Guide(description: "Number of the card in the list that tests the same fact, or 0 if none does") var number: Int
    }

    @Generable
    struct Verdict {
        @Guide(description: "What card A tests, in a few words") var a: String
        @Guide(description: "What card B tests, in a few words") var b: String
        @Guide(description: "True only if they test the same fact") var same: Bool
    }

    private static let rule = """
    You find duplicate flashcards. Two cards are duplicates only if they test the same fact. Cards about different algorithms, operations or \
    definitions are not duplicates, even if their answers match.
    """

    static let onDevice = DuplicateFinder(
        isAvailable: { SystemLanguageModel.default.isAvailable },
        pick: { card, list in
            let session = LanguageModelSession(instructions: rule), lines = list.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
            let number = try await session.respond(to: "New card: \(card)\n\nList:\n\(lines)", generating: Pick.self, options: GenerationOptions(sampling: .greedy)).content.number
            return number > 0 ? number - 1 : nil
        },
        isSame: { card, other in
            let session = LanguageModelSession(instructions: rule)
            return try await session.respond(to: "Card A: \(card)\nCard B: \(other)", generating: Verdict.self, options: GenerationOptions(sampling: .greedy)).content.same
        }
    )
}
