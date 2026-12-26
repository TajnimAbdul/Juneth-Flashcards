import Foundation
import MCP

/// What Claude can do with the library.
struct LibraryTools {
    let store: LibraryStore

    nonisolated static let instructions = "Reads the user's flashcard library in the Juneth Flashcard app on this Mac."

    nonisolated static let all = [
        Tool(name: "list_decks", description: "Lists every deck, with its ID and how many cards it has.", annotations: [.readOnly, .closedWorld])
    ]

    func run(_ call: ToolCall) -> ToolReply {
        switch call.tool {
        case "list_decks":
            ToolReply(text: store.decks.map { "\($0.title) (\(counted($0.cards.count, "card"))) id: \($0.id)" }.joined(separator: "\n"))
        default:
            ToolReply(text: "There's no tool called \(call.tool).", isError: true)
        }
    }
}
