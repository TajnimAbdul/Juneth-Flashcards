import Foundation
import MCP

/// How the tutor reads and writes what the learner knows. The app works out how likely that is: the tutor only says how
/// a question was answered.
struct MemoryTools {
    let store: LibraryStore

    static let all: [Value] = [
        tool("read_prerequisites", "Reads what the learner should know before a card makes sense, and whether they do.", ["card_id": id("card")], ["card_id"]),
        tool(
            "set_prerequisites", """
            Says what the learner should know before a card makes sense, in place of what was there. Include notation, and give everything needed, not only \
            what's new. \(AssumedKnowledge.summary) Each is a card that teaches it, or else a topic. A topic is atomic, so small that it has no topics inside it: "what n means in a graph", not "graph theory". \
            Look for one with search_topics first. The reply says which of them the learner knows.
            """,
            ["card_id": id("card"), "prerequisites": [
                "type": "array", "maxItems": 20,
                "items": ["type": "object", "properties": [
                    "card_id": id("card that teaches it"), "topic_id": id("topic, if there's one already"), "topic": ["type": "string", "description": "The name of a new topic, in a few words."]
                ]]
            ]], ["card_id", "prerequisites"]
        ),
        tool(
            "search_topics", """
            Finds topics in the memory bank with names like these, and whether the learner knows them. The start of a word is enough. Give everything \
            you want to look up at once, and don't call it again for more words.
            """,
            ["texts": ["type": "array", "minItems": 1, "maxItems": .int(mostSearches), "items": ["type": "string"]]], ["texts"]
        ),
        tool(
            "record_topic_result", """
            Records how the learner answered a question of yours about a topic, also when it's asked again after an explanation. Call it for each topic that the \
            question tested. Something they only used or wrote on the way doesn't count as right. The reply says how that compares with what was expected.
            """,
            [
                "topic_id": id("topic"), "result": ["type": "string", "enum": .array(Topic.Grade.allCases.map { .string($0.rawValue) })],
                "question": ["type": "string", "description": "The question you asked that tested this topic, in a few words. Only a mistake can be recorded without one, as wrong."]
            ], ["topic_id", "result"]
        ),
        tool(
            "note_gap", """
            Notes that a question of the learner's shows a gap: they clearly don't know something, so it should be asked about later. Never for a question that may only be curiosity, \
            nor for what the card they're asking about teaches itself, nor for school basics that set_prerequisites leaves out. Give the topic_id if there's a topic for it, or else the name of a new one, \
            as small as in set_prerequisites. The app first shows you what's like it, so that nothing is there twice.
            """,
            [
                "topic_id": id("topic, if there's one already"), "topic": ["type": "string", "description": "The name of a new topic, in a few words."],
                "other_names": ["type": "array", "maxItems": 6, "items": ["type": "string"], "description": "What else a new topic is called."],
                "is_new": ["type": "boolean", "description": "True once you've been shown what's like it, and none of that is the same."],
                "needed_for_card": id("card they're asking about, if they need the topic to understand it. The topic is then one of its prerequisites")
            ], []
        ),
        tool("set_topic_known", "Records that the learner says they know a topic, or that they don't. It isn't for your own judgement.", ["topic_id": id("topic"), "known": ["type": "boolean"]], ["topic_id", "known"]),
        tool("link_topic_to_card", "Call it after making a card that teaches a topic. From then on, how well the card is known counts for the topic.", ["topic_id": id("topic"), "card_id": id("card")], ["topic_id", "card_id"])
    ]

    static func has(_ tool: String) -> Bool { all.contains { $0.objectValue?["name"]?.stringValue == tool } }

    private static func id(_ what: String) -> Value { ["type": "string", "description": .string("The ID of the \(what).")] }

    private static func tool(_ name: String, _ description: String, _ properties: [String: Value], _ required: [String]) -> Value {
        ["type": "function", "name": .string(name), "description": .string(description), "parameters": [
            "type": "object", "properties": .object(properties), "required": .array(required.map { .string($0) })
        ]]
    }

    // MARK: Running

    func run(_ call: ToolCall) -> TutorTools.Result {
        do {
            let value = try result(of: call)
            return .init(text: Self.json(value))
        } catch {
            return .init(text: error.localizedDescription, isError: true)
        }
    }

    static func json(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    private func result(of call: ToolCall) throws -> Value {
        switch call.tool {
        case "read_prerequisites":
            let card = try card(call)
            return Self.prerequisites(of: card, in: store) ?? ["note": "They haven't been worked out yet. Use set_prerequisites."]
        case "set_prerequisites":
            let card = try card(call)
            guard let list = call.arguments["prerequisites"]?.arrayValue else { throw ToolError("prerequisites must be a list.") }
            // All of them are looked at before any is saved.
            let known = try list.map { try prerequisite($0.objectValue ?? [:]) }
            store.setPrerequisites(known.map { $0() }, of: card.id)
            return store.card(card.id).flatMap { Self.prerequisites(of: $0, in: store) } ?? []
        case "search_topics":
            return searchTopics(call)
        case "record_topic_result":
            let topic = try topic(call)
            guard let grade = call.arguments["result"]?.stringValue.flatMap(Topic.Grade.init) else { throw ToolError("result must be right, partly or wrong.") }
            guard grade == .wrong || !TutorPrompt.isBlank(call.arguments["question"]?.stringValue ?? "") else {
                throw ToolError("Nothing was recorded, as only a question that you asked can show that they know it. If you asked one, give it as question. If not, leave this topic.")
            }
            guard let new = store.record(grade, for: topic.id), let result = new.results.last else { throw missing("topic") }
            var fields: [String: Value] = [
                "topic": .string(new.name), "ask_again_in_days": .int(new.wait),
                "went": .string(result.isAsGood ? "as well as expected or better, so leave it for the rest of this chat" : "worse than hoped, so explain it and ask about it again near the end of the chat")
            ]
            if let expected = result.expected { fields["was_expected_percent"] = .int(Int((expected * 100).rounded())) }
            return .object(fields)
        case "note_gap": return try noteGap(call)
        case "set_topic_known":
            let topic = try topic(call)
            guard let isKnown = call.arguments["known"]?.boolValue else { throw ToolError("known must be true or false.") }
            store.setKnown(isKnown, topic: topic.id)
            return ["topic": .string(topic.name), "known": .bool(isKnown)]
        case "link_topic_to_card":
            let topic = try topic(call), card = try card(call)
            store.give(topic.id, card: card.id)
            return ["topic": .string(topic.name), "card": .string(card.title)]
        default:
            throw ToolError("There's no tool called \(call.tool).")
        }
    }

    /// The most things to look up at once.
    private static let mostSearches = 12

    private func searchTopics(_ call: ToolCall) -> Value {
        // Chats from before it took several have it as text.
        let texts = (call.arguments["texts"]?.arrayValue?.compactMap(\.stringValue) ?? [call.arguments["text"]?.stringValue ?? ""]).prefix(Self.mostSearches)
        let results = texts.map { (text: $0, topics: store.topics(like: $0)) }, bank = store.memoryBank
        // The best few for each, so that one with many doesn't hide the rest.
        var shown: Set<Topic.ID> = []
        let topics = results.flatMap { $0.topics.prefix(results.count > 1 ? 8 : 30) }.filter { shown.insert($0.id).inserted }
        var fields: [String: Value] = [
            "topics": .array(topics.map { Self.value($0, bank.standing(of: $0), withNames: true) }), "total": .int(Set(results.flatMap { $0.topics.map(\.id) }).count)
        ]
        let missing = results.filter(\.topics.isEmpty).map(\.text)
        if results.count > 1, !missing.isEmpty { fields["nothing_like"] = .array(missing.map { .string($0) }) }
        return .object(fields)
    }

    /// The most new topics for one question of the learner's.
    static let mostNewTopics = 2

    /// Whether it would make a new topic.
    func isAdding(_ call: ToolCall) -> Bool {
        call.tool == "note_gap" && (call.arguments["topic_id"]?.stringValue ?? "").isEmpty && store.knownTopic(named: call.arguments["topic"]?.stringValue ?? "") == nil
    }

    private func noteGap(_ call: ToolCall) throws -> Value {
        let card = call.arguments["needed_for_card"]?.stringValue?.isEmpty == false ? try card(call, "needed_for_card") : nil
        let isAdding = isAdding(call), topic: Topic
        if isAdding {
            let name = call.arguments["topic"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty, name.count <= 120 else { throw ToolError("Give a topic_id, or a topic with a short name.") }
            let names = (call.arguments["other_names"]?.arrayValue ?? []).compactMap(\.stringValue).filter { !$0.isEmpty && $0.count <= 120 }
            if call.arguments["is_new"]?.boolValue != true, let alike = alike([name] + names) { return alike }
            topic = store.topic(named: name, or: names.isEmpty ? nil : Array(names.prefix(6)))
        } else if let known = store.knownTopic(named: call.arguments["topic"]?.stringValue ?? ""), (call.arguments["topic_id"]?.stringValue ?? "").isEmpty {
            topic = known
        } else {
            topic = try self.topic(call)
        }
        if let teacher = store.memoryBank.card(for: topic), !teacher.isNew {
            return ["note": .string("Nothing was noted, as the flashcard “\(teacher.title)” teaches this and its ratings say how well it's known.")]
        }
        store.noteGap(in: topic.id)
        var fields: [String: Value] = ["topic_id": .string(topic.id.uuidString), "topic": .string(topic.name), "noted": true, "is_new": .bool(isAdding)]
        if let card {
            if let needed = card.prerequisites {
                store.setPrerequisites(needed + [.topic(topic.id)], of: card.id)
            } else {
                fields["note"] = "The card's prerequisites haven't been worked out yet, so this isn't one of them. Use set_prerequisites."
            }
        } else if topic.cardID.flatMap(store.card) == nil, !store.decks.flatMap(\.cards).contains(where: { $0.prerequisites?.contains(.topic(topic.id)) == true }) {
            fields["note"] = "No card needs this, so nothing would bring it up again. After you've explained it, offer in one short sentence to make a card for it, and link that to the topic if they say yes."
        }
        return .object(fields)
    }

    /// What may already cover a new topic, for the tutor to look at first. `nil` if nothing does.
    private func alike(_ names: [String]) -> Value? {
        var seen: Set<Topic.ID> = []
        let topics = names.flatMap { store.topics(like: $0) }.filter { seen.insert($0.id).inserted }.prefix(10)
        let cards = store.decks.flatMap(\.cards).filter { card in
            !card.isBlank && names.contains { name in [card.name, card.question].compactMap { $0 }.contains { Topic.likeness(name, $0) == 1 } }
        }.prefix(5)
        guard !topics.isEmpty || !cards.isEmpty else { return nil }
        let bank = store.memoryBank
        return [
            "noted": false, "topics": .array(topics.map { Self.value($0, bank.standing(of: $0), withNames: true) }),
            "cards": .array(cards.map { ["card_id": .string($0.id.uuidString), "card": .string($0.title)] }),
            "note": "If one of these topics is the same idea, also if only one of its other_names is, call note_gap again with its topic_id. If one of these cards teaches exactly this, leave it, as its ratings say how well it's known. Otherwise call it again with is_new."
        ]
    }

    /// Returns what makes it, as a new topic should only be made once the whole list has been understood.
    private func prerequisite(_ fields: [String: Value]) throws -> () -> Prerequisite {
        func id(_ name: String) throws -> UUID? {
            guard let text = fields[name]?.stringValue, !text.isEmpty else { return nil }
            guard let id = UUID(uuidString: text) else { throw ToolError("\(name) isn't an ID. For a new topic, give its name as topic.") }
            return id
        }
        if let card = try id("card_id") {
            guard store.card(card) != nil else { throw missing("card") }
            return { .card(card) }
        }
        if let topic = try id("topic_id") {
            guard store.topic(topic) != nil else { throw missing("topic") }
            return { .topic(topic) }
        }
        let name = fields["topic"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty, name.count <= 120 else { throw ToolError("Each prerequisite needs a card_id, a topic_id, or a topic with a short name.") }
        return { .topic(store.topic(named: name).id) }
    }

    private func card(_ call: ToolCall, _ name: String = "card_id") throws -> Card {
        guard let card = call.arguments[name]?.stringValue.flatMap(UUID.init).flatMap({ store.card($0) }) else { throw missing("card") }
        return card
    }

    private func topic(_ call: ToolCall) throws -> Topic {
        guard let topic = call.arguments["topic_id"]?.stringValue.flatMap(UUID.init).flatMap({ store.topic($0) }) else { throw missing("topic") }
        return topic
    }

    private func missing(_ what: String) -> ToolError {
        ToolError("There's no \(what) with this ID. " + (what == "topic" ? "Use search_topics or read_prerequisites to find it." : "Use search_cards to find it."))
    }

    // MARK: Telling the tutor

    /// `nil` if they haven't been worked out.
    static func prerequisites(of card: Card, in store: LibraryStore) -> Value? {
        guard let prerequisites = card.prerequisites else { return nil }
        let bank = store.memoryBank
        return ["prerequisites": .array(prerequisites.compactMap { prerequisite in
            guard let standing = bank.standing(of: prerequisite) else { return nil }
            switch prerequisite.kind {
            case .topic: return store.topic(prerequisite.id).map { value($0, standing) }
            case .card: return store.card(prerequisite.id).map { status(["card_id": .string($0.id.uuidString), "card": .string($0.title)], standing) }
            }
        })]
    }

    /// - Parameter withNames: What else it's called, to compare it with something new. It would only cost more in a card's list.
    private static func value(_ topic: Topic, _ standing: Standing, withNames: Bool = false) -> Value {
        var fields: [String: Value] = ["topic_id": .string(topic.id.uuidString), "topic": .string(topic.name)]
        if withNames, let names = topic.otherNames { fields["other_names"] = .array(names.map { .string($0) }) }
        if !topic.results.isEmpty {
            fields["results"] = .array(topic.results.suffix(5).map { [
                "on": .string($0.date.formatted(.iso8601.year().month().day())), "result": .string($0.grade.rawValue)
            ] })
        }
        return status(fields, standing)
    }

    private static func status(_ fields: [String: Value], _ standing: Standing) -> Value {
        var fields = fields
        fields["status"] = standing.isKnown ? "known" : "test first"
        fields["why"] = .string(standing.text)
        if let chance = standing.chance { fields["chance_percent"] = .int(Int((chance * 100).rounded())) }
        return .object(fields)
    }
}
