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
        /// Whether it came the same day as the learner showed that they didn't know it, so it had just been explained.
        /// A right answer then says much less. `nil` for no.
        var isTaught: Bool?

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

        /// The learner can forget what they say they know. It fades like one right answer.
        func isStillKnown(on now: Date) -> Bool {
            isKnown && Topic.isEnough(FSRS.recall(after: max(0, now.timeIntervalSince(date) / 86_400), of: Self.memory), after: now.timeIntervalSince(date))
        }

        private static let memory = FSRS.memory(after: Grade.right.rating, days: 0, from: nil)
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
    /// When a question of theirs showed that they may not know it. It counts for less than a wrong answer: the topic is asked
    /// about next time, but what's remembered of it stays the same.
    var askedOn: Date?
    /// A card that teaches it. From its first rating on, how well that's known is what counts, and the results stay as history.
    var cardID: Card.ID?

    /// The chance of it being known, which drops every day. `nil` in the first day after an answer: FSRS starts from
    /// certainty, even after a wrong one.
    func recall(on date: Date) -> Double? {
        guard let memory, let last = results.last else { return nil }
        let days = date.timeIntervalSince(last.date) / 86_400
        return days < 1 ? nil : FSRS.recall(after: days, of: memory)
    }

    /// Whether something that's this likely to be known can be left alone. Never for longer than a card, as the learner has
    /// exams to be ready for.
    static func isEnough(_ chance: Double, after seconds: TimeInterval) -> Bool {
        chance >= Standing.enough && seconds <= Card.longestWait * 86_400
    }

    /// In how many days it's asked about again, if it was last answered today.
    var wait: Int {
        guard let memory, let last = results.last, last.grade != .wrong else { return 0 }
        return Int(min(Card.longestWait, max(1, FSRS.interval(for: memory, target: Standing.enough).rounded())))
    }

    mutating func record(_ grade: Grade, on date: Date) { record(grade, on: date, isTaught: isJustTaught(on: date)) }

    private mutating func record(_ grade: Grade, on date: Date, isTaught: Bool) {
        let days = results.last.map { max(0, date.timeIntervalSince($0.date) / 86_400) } ?? 0
        let result = Result(date: date, grade: grade, expected: recall(on: date), isTaught: isTaught ? true : nil)
        // They only repeat what they've just been told. For a first answer, that's as after a wrong one. Later, it doesn't
        // say that they've remembered it since the last.
        if isTaught, memory == nil { memory = FSRS.memory(after: Grade.wrong.rating, days: 0, from: nil) }
        if !isTaught || results.isEmpty || grade != .right { memory = FSRS.memory(after: grade.rating, days: days, from: memory) }
        results.append(result)
    }

    /// Whether the learner has shown or said in the last day that they don't know it, and hasn't been asked since.
    private func isJustTaught(on date: Date) -> Bool {
        let unknown = [askedOn, statement.flatMap { $0.isKnown ? nil : $0.date }].compactMap { $0 }.max()
        guard let unknown, unknown > results.last?.date ?? .distantPast else { return false }
        return date.timeIntervalSince(unknown) < 86_400
    }

    /// Takes in another topic that turned out to be the same, with everything known about it.
    mutating func absorb(_ other: Topic) {
        let all = (results + other.results).sorted { $0.date < $1.date }
        (results, memory) = ([], nil)
        for result in all { record(result.grade, on: result.date, isTaught: result.isTaught ?? false) }
        var names = otherNames ?? []
        for name in [other.name] + (other.otherNames ?? []) where !([self.name] + names).contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) { names.append(name) }
        otherNames = names.isEmpty ? nil : names
        statement = [statement, other.statement].compactMap { $0 }.max { $0.date < $1.date }
        askedOn = [askedOn, other.askedOn].compactMap { $0 }.max()
        cardID = cardID ?? other.cardID
    }

    // MARK: Undoing

    /// Whether the same is known about it, whatever it's called.
    func isAsKnown(as other: Topic) -> Bool {
        results == other.results && memory == other.memory && statement == other.statement && askedOn == other.askedOn && cardID == other.cardID
    }

    /// Takes over what was known about it before. `nil` for nothing.
    mutating func know(as other: Topic?) {
        (results, memory, statement) = (other?.results ?? [], other?.memory, other?.statement)
        (askedOn, cardID) = (other?.askedOn, other?.cardID)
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

    /// By its name, or by another one that's long enough to mean only this. "network" and "du/dx" are used for many things.
    func isSame(as name: String) -> Bool {
        let words = Self.words(in: name)
        guard Self.words(in: self.name) != words else { return true }
        return words.count { $0.count > 2 } > 1 && (otherNames ?? []).contains { Self.words(in: $0) == words }
    }

    /// From 0 to 1, by whichever of its names is most alike.
    func likeness(to name: String) -> Double { ([self.name] + (otherNames ?? [])).map { Self.likeness($0, name) }.max() ?? 0 }

    /// How many of the words in the shorter one are in the other too, from 0 to 1. The start of a word will do, so that
    /// "relax" finds "relaxing" and "relaxation".
    static func likeness(_ one: String, _ other: String) -> Double {
        let sides = [KnowledgeSearch.words(one), KnowledgeSearch.words(other)].sorted { $0.count < $1.count }
        guard !sides[0].isEmpty else { return 0 }
        let shared = sides[0].count { word in sides[1].contains { $0 == word || min($0.count, word.count) > 3 && ($0.hasPrefix(word) || word.hasPrefix($0)) } }
        return Double(shared) / Double(sides[0].count)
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
        /// It has a card of its own. A topic says which one, or a wrong one couldn't be noticed.
        case card(mastery: Double, title: String? = nil)
        case newCard
        case said(Date, isKnown: Bool)
        /// A question of theirs showed that they may not know it.
        case asked(Date)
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
    var calendar = Calendar.current

    func standing(of prerequisite: Prerequisite) -> Standing? {
        switch prerequisite.kind {
        case .topic: topics.first { $0.id == prerequisite.id }.map(standing)
        case .card: cards.first { $0.id == prerequisite.id }.map { card in
                // What's known about the topic it teaches says more than that it's new.
                card.isNew ? topics.first { $0.cardID == card.id }.map(standing) ?? standing(of: card) : standing(of: card)
            }
        }
    }

    /// The card that teaches a topic, unless it's been deleted.
    func card(for topic: Topic) -> Card? { topic.cardID.flatMap { id in cards.first { $0.id == id } } }

    /// A topic that a card teaches counts as that card.
    func place(of prerequisite: Prerequisite) -> Prerequisite.Place? {
        guard let reason = standing(of: prerequisite)?.reason else { return nil }
        if prerequisite.kind == .card || topics.contains(where: { $0.id == prerequisite.id && card(for: $0) != nil }) { return .card }
        return switch reason {
        case .card, .newCard: .card
        case .never: .notInBank
        case .said, .asked, .tested, .implied, .doubt: .inBank
        }
    }

    func standing(of card: Card) -> Standing {
        card.isNew ? Standing(isKnown: false, reason: .newCard) : Standing(isKnown: card.isKnown, reason: .card(mastery: card.mastery.progress))
    }

    func standing(of topic: Topic) -> Standing {
        let card = card(for: topic)
        if let card, !card.isNew { return Standing(isKnown: card.isKnown, reason: .card(mastery: card.mastery.progress, title: card.plainTitle)) }
        // Until the card's first rating, only this says anything about it.
        let own = ownStanding(of: topic)
        return own.reason == .never ? card.map(standing) ?? own : own
    }

    /// By what's known about the topic itself.
    private func ownStanding(of topic: Topic) -> Standing {
        let users = cards.filter { $0.prerequisites?.contains(.topic(topic.id)) ?? false }
        let tested = topic.results.last, said = topic.statement
        let latest = [tested?.date, said?.date, topic.askedOn].compactMap { $0 }.max() ?? .distantPast

        // What happened last counts most.
        let failures = users.compactMap { card in forgotten(card).map { (card: card, date: $0) } }
        if let failed = failures.filter({ $0.date > latest }).max(by: { $0.date < $1.date }) {
            return Standing(isKnown: false, reason: .doubt(failed.card.plainTitle))
        }
        let implying = users.filter { $0.isKnown && ($0.reviews.last?.date ?? $0.reviewedOn ?? .distantPast) > latest }.map(\.plainTitle)
        if let asked = topic.askedOn, asked == latest {
            return implying.isEmpty ? Standing(isKnown: false, reason: .asked(asked)) : Standing(isKnown: true, reason: .implied(by: implying))
        }
        if let said, said.date >= tested?.date ?? .distantPast {
            let isKnown = said.isStillKnown(on: now)
            // Once their word has faded, a card can still show it.
            if isKnown || !said.isKnown || implying.isEmpty { return Standing(isKnown: isKnown, reason: .said(said.date, isKnown: said.isKnown)) }
        } else if let tested {
            let chance = topic.recall(on: now)
            // After a wrong answer, it takes a better one.
            let isKnown = tested.grade != .wrong && Topic.isEnough(chance ?? 1, after: now.timeIntervalSince(tested.date))
            if isKnown || implying.isEmpty { return Standing(isKnown: isKnown, reason: .tested(tested, chance: chance)) }
        }
        return implying.isEmpty ? Standing(isKnown: false, reason: .never) : Standing(isKnown: true, reason: .implied(by: implying))
    }

    /// When a card was last forgotten, unless it's been remembered on a later day. It comes back in the same session until
    /// it's rated better, which says little. A card that's only being learned hasn't been forgotten.
    private func forgotten(_ card: Card) -> Date? {
        guard let again = card.reviews.last(where: { $0.rating == .again })?.date, let last = card.reviews.last else { return nil }
        let day = calendar.studyDay(for: again)
        guard card.startedOn.map({ calendar.studyDay(for: $0) < day }) ?? true else { return nil }
        return last.rating == .again || calendar.studyDay(for: last.date) == day ? again : nil
    }
}

nonisolated extension Standing {
    /// For the learner.
    var text: String {
        func day(_ date: Date) -> String { date.formatted(.dateTime.day().month()) }
        switch reason {
        case .card(let mastery, let title):
            return (isKnown ? "Known, at " : "Not known yet, at ") + mastery.percentText + (title.map { " on “\($0)”" } ?? "")
        case .newCard: return "A new card"
        case .said(let date, true): return isKnown ? "You said you know it, on \(day(date))" : "You said you knew it, on \(day(date))"
        case .said(let date, false): return "You said you don't know it, on \(day(date))"
        case .asked(let date): return "Unsure since a question you asked on \(day(date))"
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
