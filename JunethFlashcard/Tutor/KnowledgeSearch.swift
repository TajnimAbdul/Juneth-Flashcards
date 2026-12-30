import Foundation

/// Finds the topics and cards that may be the same as something the learner needs to know. It goes by words, so each thing
/// is looked for by several names: "time complexity" and "O(n)" for "big O". A card is found by its title and its question,
/// and less easily by the rest of it. `docs/ai.md` says how that compares with
/// turning sentences into numbers.
nonisolated struct KnowledgeSearch: Sendable {
    struct Item: Sendable {
        let prerequisite: Prerequisite
        /// For Gemini to choose by.
        let text: String
        fileprivate let names: [Set<String>]
        fileprivate let rest: Set<String>
    }

    private let items: [Item]
    /// How much a word says. One that's everywhere says little.
    private let weights: [String: Double]

    /// What Gemini is shown for each thing needed, and in all.
    static let perThing = 5, most = 60
    /// A match weaker than this is only a word in common.
    private static let least = 0.3
    /// Lower, as each card that's found is then looked at.
    private static let leastForCards = 0.1
    /// For a word that's on a card, but not in its title or question.
    private static let restCounts = 0.6
    private static let longest = 160

    init(topics: [Topic], cards: [Card]) {
        items = topics.map { topic in
            Item(prerequisite: .topic(topic.id), text: Self.text(of: topic), names: ([topic.name] + (topic.otherNames ?? [])).map(Self.words), rest: [])
        } + cards.map { card in
            let rest = (card.front + card.back).map(\.text.string).joined(separator: " ")
            return Item(prerequisite: .card(card.id), text: Self.text(of: card), names: ([card.name, card.question].compactMap { $0 }).map(Self.words), rest: Self.words(rest))
        }
        var counts: [String: Int] = [:]
        for item in items { for word in item.names.reduce(item.rest, { $0.union($1) }) { counts[word, default: 0] += 1 } }
        let total = Double(items.count)
        weights = counts.mapValues { log(1 + total / Double($0)) }
    }

    static func text(of topic: Topic) -> String { topic.name + (topic.otherNames.map { " (also: \($0.joined(separator: ", ")))" } ?? "") }

    static func text(of card: Card) -> String {
        let answer = card.back.map(\.text.string).filter { !$0.isEmpty }.joined(separator: " ")
        let name = card.name.map { "\($0): " } ?? ""
        return name + "\(card.question) → \(answer)".prefix(longest)
    }

    /// The words that matter, without their endings, so that "hashing" finds "hash".
    static func words(_ text: String) -> Set<String> {
        Set(Topic.words(in: text).map { word in
            for ending in ["ing", "ed", "es", "e"] where word.count >= ending.count + 3 && word.hasSuffix(ending) { return String(word.dropLast(ending.count)) }
            return word
        })
    }

    /// The most alike for each thing, with the best of every one first. In a small library, that's everything there is.
    /// - Parameter things: Each by all its names.
    func shortlist(for things: [[String]]) -> [Item] {
        guard items.count > Self.most else { return items }
        let found = things.map { names in
            let wanted = names.map(Self.words)
            return items.indices.map { ($0, score(items[$0], wanted)) }.filter { $0.1 >= Self.least }.sorted { $0.1 > $1.1 }.prefix(Self.perThing).map(\.0)
        }
        var seen: Set<Int> = [], list: [Item] = []
        for place in 0..<Self.perThing {
            for matches in found where matches.indices.contains(place) && list.count < Self.most && seen.insert(matches[place]).inserted {
                list.append(items[matches[place]])
            }
        }
        return list
    }

    /// The cards most like another one, by any words on them.
    func mostLike(_ card: Card, among isWanted: (Card.ID) -> Bool, most: Int) -> [Card.ID] {
        let sides = [card.front, card.back].map { $0.map(\.text.string).joined(separator: " ") }
        let wanted = [card.name ?? "", card.question, sides.joined(separator: " ")].map(Self.words)
        return items.filter { $0.prerequisite.kind == .card && isWanted($0.prerequisite.id) }
            .map { ($0.prerequisite.id, score($0, wanted)) }.filter { $0.1 >= Self.leastForCards }.sorted { $0.1 > $1.1 }.prefix(most).map(\.0)
    }

    private func score(_ item: Item, _ names: [Set<String>]) -> Double {
        func weight(_ words: Set<String>) -> Double { words.reduce(0) { $0 + (weights[$1] ?? unknown) } }
        var best = 0.0
        for name in names where !name.isEmpty {
            let whole = weight(name)
            for mine in item.names where !mine.isEmpty {
                let shared = weight(name.intersection(mine)), rest = weight(name.subtracting(mine).intersection(item.rest)) * Self.restCounts
                guard shared + rest > 0 else { continue }
                // Mostly how much of the name is there, then how little else there is.
                best = max(best, (shared + rest) / whole * (0.6 + 0.4 * shared / weight(mine)))
            }
        }
        return best
    }

    /// For a word that nothing has.
    private var unknown: Double { log(1 + Double(items.count)) }
}
