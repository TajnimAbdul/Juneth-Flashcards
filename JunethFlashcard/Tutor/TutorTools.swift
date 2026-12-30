import Foundation
import MCP

/// What the tutor can do in the app: everything Claude can through the connector, with the same tools, and use the memory
/// bank.
struct TutorTools {
    let store: LibraryStore
    var craft: Craft?

    private var library: LibraryTools { LibraryTools(store: store, author: .tutor) }

    /// How they're described to Gemini. Always in the same order, as they come first in what it reads again.
    static let all: [Value] = LibraryTools.all.map { tool in
        ["type": "function", "name": .string(tool.name), "description": .string(tool.description ?? ""), "parameters": tool.inputSchema]
    } + MemoryTools.all + [[
        "type": "function", "name": "propose_cards",
        "description": "Shows the learner which cards you'd make, before making more than 20. Then stop, and wait for them to answer.",
        "parameters": ["type": "object", "required": ["topics"], "properties": ["topics": [
            "type": "array", "minItems": 1, "maxItems": 40,
            "items": ["type": "object", "required": ["topic", "cards"], "properties": ["topic": ["type": "string"], "cards": ["type": "integer", "minimum": 1]]]
        ]]]
    ]]

    /// Google's own, which Gemini uses by itself.
    static let search: Value = ["type": "google_search"]

    /// The most cards for one answer without the learner having seen a plan.
    static let mostWithoutPlan = 20

    struct Result {
        var text: String
        var isError = false
        /// What to tell the learner was done. `nil` for only looking something up.
        var note: TutorChat.Note?
    }

    func run(_ call: ToolCall) async -> Result {
        if let craft, craft.has(call.tool) { return await craft.run(call) }
        if MemoryTools.has(call.tool) { return MemoryTools(store: store).run(call) }
        // Found first, as something that's been deleted has no name.
        let name = target(of: call)
        let reply = library.run(call)
        return Result(text: reply.text, isError: reply.isError, note: reply.isError ? nil : note(call, name))
    }

    // MARK: Asking first

    static func isDeletion(_ call: ToolCall) -> Bool { call.tool.hasPrefix("delete_") }

    /// What a deletion would take away, for the learner to decide on. `nil` if there's no such thing.
    func target(of call: ToolCall) -> String? {
        func id(_ name: String) -> UUID? { call.arguments[name]?.stringValue.flatMap(UUID.init) }
        if let card = id("card_id").flatMap({ store.card($0) }) { return "the card “\(card.plainTitle)”" }
        if let deck = id("deck_id").flatMap({ store.deck($0) }) {
            return Self.isDeletion(call) ? "the deck “\(deck.title)” with \(counted(deck.cards.count, "card"))" : "“\(deck.title)”"
        }
        if let folder = id("folder_id").flatMap({ id in store.folders.first { $0.id == id } }) {
            return "the folder “\(folder.title)” with \(counted(store.decks(in: folder).count, "deck"))"
        }
        return nil
    }

    // MARK: Telling the learner

    private func note(_ call: ToolCall, _ target: String?) -> TutorChat.Note? {
        let title = call.arguments["title"]?.stringValue ?? ""
        switch call.tool {
        case "create_deck": return .init(symbol: "square.stack", text: "Made the deck “\(title)”")
        case "create_folder": return .init(symbol: "folder", text: "Made the folder “\(title)”")
        case "add_cards": return .init(symbol: "plus", text: "Added \(counted(call.arguments["cards"]?.arrayValue?.count ?? 0, "card")) to \(target ?? "a deck")")
        case "edit_card": return .init(symbol: "pencil", text: "Edited \(target ?? "a card")")
        case "set_titles":
            let titles = call.arguments["titles"]?.arrayValue ?? []
            let only = titles.count == 1 ? titles[0].objectValue?["title"]?.stringValue : nil
            return .init(symbol: "character.cursor.ibeam", text: only.map { "Titled a card “\($0)”" } ?? "Gave \(counted(titles.count, "card")) titles")
        case "delete_card", "delete_deck", "delete_folder": return .init(symbol: "trash", text: "Deleted \(target ?? "something")")
        default: return nil
        }
    }

    /// What it's doing, while the learner waits.
    static func activity(_ tool: String) -> String {
        switch tool {
        case "add_cards": "Writing cards"
        case "edit_card": "Editing"
        case "set_titles": "Writing titles"
        case "study_progress": "Looking at your progress"
        case "create_deck", "create_folder": "Tidying up"
        case let tool where MemoryTools.has(tool): "Checking what you know"
        case let tool where tool.hasPrefix("craft_"): "Reading your Craft notes"
        default: "Looking through your cards"
        }
    }
}
