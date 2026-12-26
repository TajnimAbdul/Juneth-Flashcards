import AppKit
import MCP

/// What Claude starts. It offers the tools, and passes each call on to the app, which it opens if it's closed.
nonisolated enum Connector {
    static let argument = "--mcp"

    static func main() -> Never {
        Task.detached {
            do {
                let server = await makeServer(send: reachApp)
                try await server.start(transport: StdioTransport())
                // Until Claude closes its end.
                try await server.waitUntilFinished()
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("juneth: \(error)\n".utf8))
                exit(1)
            }
        }
        dispatchMain()
    }

    static func makeServer(send: @escaping @Sendable (ToolCall) async throws -> ToolReply) async -> Server {
        let server = Server(name: "juneth-flashcard", version: "1.0.0", instructions: LibraryTools.instructions)
        for tool in LibraryTools.all {
            await server.addTool(tool) { arguments, _ in
                let reply = try await send(ToolCall(tool: tool.name, arguments: arguments))
                return .text(reply.text, isError: reply.isError)
            }
        }
        return server
    }

    /// Listing the tools doesn't open the app, only using one.
    private static func reachApp(_ call: ToolCall) async throws -> ToolReply {
        do { return try LibraryLink.send(call) } catch LibraryLink.Failure.appIsClosed {}
        let quietly = NSWorkspace.OpenConfiguration()
        quietly.activates = false
        quietly.addsToRecentItems = false
        _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: quietly)
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(100))
            do { return try LibraryLink.send(call) } catch LibraryLink.Failure.appIsClosed {}
        }
        return ToolReply(text: "Juneth Flashcard didn't open. Ask the user to open it, then try again.", isError: true)
    }
}
