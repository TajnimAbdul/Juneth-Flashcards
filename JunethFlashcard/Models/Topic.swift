import Foundation

/// Something small that the learner may know, without a flashcard to teach it. It's atomic: "what n means in a graph" is a
/// topic, and "graph theory" isn't. All of them together are the tutor's memory bank.
nonisolated struct Topic: Codable, Identifiable, Hashable, Sendable {
    /// How a question about it was answered.
    enum Grade: String, Codable, CaseIterable, Sendable {
        case right, partly, wrong

        /// What FSRS makes of it.
        var rating: Rating {
            switch self {
            case .right: .good
            case .partly: .hard
            case .wrong: .again
            }
        }
    }

    struct Result: Codable, Hashable, Sendable {
        var date: Date
        var grade: Grade
        /// How likely it was to be known just before, from 0 to 1. `nil` the first time, and on the day of the one before,
        /// when it says nothing.
        var expected: Double?

        /// Whether it went at least as well as could be expected. A first answer has to be right.
        var isAsGood: Bool {
            switch grade {
            case .right: true
            // Half known is as good as it could be, if it was mostly expected to be forgotten.
            case .partly: expected.map { $0 < 0.6 } ?? false
            case .wrong: false
            }
        }
    }

    /// What the learner says themself.
    struct Statement: Codable, Hashable, Sendable {
        var isKnown: Bool
        var date: Date
    }

    var id = UUID()
    var name: String
    /// What else it's called, to find it by.
    var otherNames: [String]?
    /// Every time it was asked about, oldest first.
    var results: [Result] = []
    /// `nil` until the first of them.
    var memory: Memory?
    var statement: Statement?
    /// A card that was made for it. From then on, how well that's known is what counts, and the results stay as history.
    var cardID: Card.ID?

    /// The chance of it being known, which drops every day. `nil` in the first day after an answer: FSRS starts from
    /// certainty, even after a wrong one.
    func recall(on date: Date) -> Double? {
        guard let memory, let last = results.last else { return nil }
        let days = date.timeIntervalSince(last.date) / 86_400
        return days < 1 ? nil : FSRS.recall(after: days, of: memory)
    }

    mutating func record(_ grade: Grade, on date: Date) {
        let days = results.last.map { max(0, date.timeIntervalSince($0.date) / 86_400) } ?? 0
        let result = Result(date: date, grade: grade, expected: recall(on: date))
        memory = FSRS.memory(after: grade.rating, days: days, from: memory)
        results.append(result)
    }

    // MARK: Names

    private static let small: Set<String> = [
        "a", "an", "the", "of", "in", "by", "for", "to", "and", "or", "what", "is", "are", "does", "do", "how", "it", "mean", "means", "meaning",
        "notation", "definition", "concept", "idea"
    ]

    /// The words that matter in a name, so that "big O" and "big-O notation" are the same.
    static func words(in name: String) -> Set<String> {
        let words = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let kept = words.filter { !small.contains($0) }
        return Set((kept.isEmpty ? words : kept).map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 })
    }

    func isSame(as name: String) -> Bool { Self.words(in: self.name) == Self.words(in: name) }

    /// From 0 to 1.
    func likeness(to name: String) -> Double {
        let mine = Self.words(in: self.name), other = Self.words(in: name)
        return mine.isEmpty || other.isEmpty ? 0 : Double(mine.intersection(other).count) / Double(min(mine.count, other.count))
    }
}

/// Something to know before a card makes sense: a topic, or another card.
nonisolated struct Prerequisite: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case topic, card }

    var kind: Kind
    var id: UUID

    static func topic(_ id: Topic.ID) -> Prerequisite { .init(kind: .topic, id: id) }
    static func card(_ id: Card.ID) -> Prerequisite { .init(kind: .card, id: id) }
}

nonisolated extension Prerequisite {
    /// Where the learner finds it.
    enum Place: CaseIterable, Sendable {
        case card
        /// There's something in the memory bank to go by.
        case inBank
        /// Nothing is known about it yet.
        case notInBank
    }
}

nonisolated extension Card {
    /// Known well enough to build on, and to take what it needs as known too.
    var isKnown: Bool { !isNew && mastery.progress >= Self.knownFrom && reviews.last?.rating != .again }
    static let knownFrom = 0.48
}

/// Whether the learner knows something, and why the app thinks so.
nonisolated struct Standing: Hashable, Sendable {
    enum Reason: Hashable, Sendable {
        /// It has a card of its own.
        case card(mastery: Double)
        case newCard
        case said(Date)
        /// The chance isn't there on the first day.
        case tested(Topic.Result, chance: Double?)
        /// These cards need it, and they're known.
        case implied(by: [String])
        /// A card that needs it was forgotten since. That may have been for another reason.
        case doubt(String)
        case never
    }

    var isKnown: Bool
    var reason: Reason

    /// Asked about again once it's less likely than this to be known.
    static let enough = 0.8
}

/// Works out what the learner knows, from the topics and from every card.
nonisolated struct MemoryBank {
    let topics: [Topic]
    let cards: [Card]
    let now: Date

    func standing(of prerequisite: Prerequisite) -> Standing? {
        switch prerequisite.kind {
        case .topic: topics.first { $0.id == prerequisite.id }.map(standing)
        case .card: cards.first { $0.id == prerequisite.id }.map(standing)
        }
    }

    /// A topic that a card was made for counts as that card.
    func place(of prerequisite: Prerequisite) -> Prerequisite.Place? {
        guard let reason = standing(of: prerequisite)?.reason else { return nil }
        return switch reason {
        case .card, .newCard: .card
        case .never: .notInBank
        case .said, .tested, .implied, .doubt: .inBank
        }
    }

    func standing(of card: Card) -> Standing {
        card.isNew ? Standing(isKnown: false, reason: .newCard) : Standing(isKnown: card.isKnown, reason: .card(mastery: card.mastery.progress))
    }

    func standing(of topic: Topic) -> Standing {
        if let card = topic.cardID.flatMap({ id in cards.first { $0.id == id } }) { return standing(of: card) }
        let users = cards.filter { $0.prerequisites?.contains(.topic(topic.id)) ?? false }
        let tested = topic.results.last, said = topic.statement
        let latest = [tested?.date, said?.date].compactMap { $0 }.max() ?? .distantPast

        // What happened last counts most.
        if let failed = users.filter({ $0.reviews.last.map { $0.rating == .again && $0.date > latest } ?? false }).max(by: { $0.reviews.last!.date < $1.reviews.last!.date }) {
            return Standing(isKnown: false, reason: .doubt(failed.title))
        }
        if let said, said.date >= tested?.date ?? .distantPast { return Standing(isKnown: said.isKnown, reason: .said(said.date)) }
        let implying = users.filter { $0.isKnown && ($0.reviews.last?.date ?? $0.reviewedOn ?? .distantPast) > latest }.map(\.title)
        if let tested {
            let chance = topic.recall(on: now)
            // After a wrong answer, it takes a better one.
            let isKnown = tested.grade != .wrong && chance ?? 1 >= Standing.enough
            if isKnown || implying.isEmpty { return Standing(isKnown: isKnown, reason: .tested(tested, chance: chance)) }
        }
        return implying.isEmpty ? Standing(isKnown: false, reason: .never) : Standing(isKnown: true, reason: .implied(by: implying))
    }
}

nonisolated extension Standing {
    /// For the learner.
    var text: String {
        func day(_ date: Date) -> String { date.formatted(.dateTime.day().month()) }
        switch reason {
        case .card(let mastery): return isKnown ? "Known, at \(mastery.percentText)" : "Not known yet, at \(mastery.percentText)"
        case .newCard: return "A new card"
        case .said(let date): return isKnown ? "You said you know it, on \(day(date))" : "You said you don't know it, on \(day(date))"
        case .tested(let result, let chance):
            let outcome = switch result.grade {
            case .right: "Right"
            case .partly: "Partly right"
            case .wrong: "Wrong"
            }
            return "\(outcome) on \(day(result.date))" + (chance.map { ", \($0.percentText) likely today" } ?? "")
        case .implied(let cards): return "Known from “\(cards[0])”" + (cards.count > 1 ? " and \(counted(cards.count - 1, "other card"))" : "")
        case .doubt(let card): return "Unsure since you forgot “\(card)”"
        case .never: return "Not tested yet"
        }
    }

    var chance: Double? { if case .tested(_, let chance) = reason { chance } else { nil } }
}
