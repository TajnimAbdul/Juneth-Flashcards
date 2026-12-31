import Foundation
import MCP
import Testing
@testable import JunethFlashcard

/// Stands in for Claude Code and the script that starts it. It writes what Claude Code writes, and really uses the
/// app's tools at the address it's given, which is on this Mac.
nonisolated final class FakeClaude: @unchecked Sendable {
    enum Act {
        case says([String])
        /// All in one message, and used one after the other.
        case uses([(name: String, input: String)])
        /// A web search, and what it gave.
        case searches(String)
        /// It gives up, as it does when it's signed out or out of usage.
        case fails(code: String, message: String)
        case limit(resets: Double)
        case writes(String)
        /// Goes on until it's stopped.
        case waits
        /// Ends without having answered.
        case dies
    }

    struct Request {
        let arguments: [String]
        let ticket: String
        let content: [Value]

        var model: String { arguments[0] }
        var effort: String? { arguments.count > 3 ? arguments[3] : nil }
        var instructions: String { arguments[1] }
        /// Everything written in it, in order.
        var texts: [String] { content.compactMap { $0.objectValue?["text"]?.stringValue } }
        var text: String { texts.joined(separator: "\n") }
    }

    private let lock = NSLock()
    private var answers: [[Act]]
    private var received: [Request] = []
    private var forms: [[Act]] = []
    private var formsReceived: [Request] = []
    private var given: [(name: String, text: String, isError: Bool)] = []
    private var listed: [[Value]] = []
    private var stops = 0
    private var isThere: Bool

    /// - Parameter answers: One for each time it's started, in order. After the last, it dies.
    init(_ answers: [Act]..., isInPlace: Bool = true) { (self.answers, isThere) = (answers, isInPlace) }

    var requests: [Request] { lock.withLock { received } }
    /// Those for prerequisites, which are kept apart as in `FakeGemini`. Without an answer for them, it's busy.
    var formRequests: [Request] { lock.withLock { formsReceived } }
    func addForm(_ acts: Act...) { lock.withLock { forms.append(acts) } }
    /// Fills in the form with this JSON.
    func addForm(_ json: String) { addForm(.uses([(ClaudeCode.form, json)])) }
    /// What the app's tools gave back.
    var results: [(name: String, text: String, isError: Bool)] { lock.withLock { given } }
    /// The tools it was offered each time.
    var tools: [[Value]] { lock.withLock { listed } }
    /// How often it was stopped while it was still busy.
    var timesStopped: Int { lock.withLock { stops } }
    /// As when the learner takes the script away.
    var isInPlace: Bool {
        get { lock.withLock { isThere } }
        set { lock.withLock { isThere = newValue } }
    }

    /// What it says its models are, as IDs. `nil` for a copy of the script from before it could say.
    var models: [String: String]? {
        get { lock.withLock { known } }
        set { lock.withLock { known = newValue } }
    }
    private var known: [String: String]?

    var code: ClaudeCode {
        ClaudeCode { [self] in isInPlace } run: { [self] arguments, input, output in try await run(arguments, input, output) }
    }

    private func run(_ arguments: [String], _ input: FileHandle, _ output: FileHandle) async throws {
        if arguments == ["models"] {
            let list = (models ?? [:]).map { #"{"value":"\#($0)","resolvedModel":"\#($1)","supportedEffortLevels":["low","medium","high","xhigh","max","later"]}"# }
            let reply = models == nil ? #"{"type":"juneth","error":"bad request"}"# : #"{"type":"control_response","response":{"response":{"models":[\#(list.joined(separator: ","))]}}}"#
            return try output.write(contentsOf: Data((reply + "\n").utf8))
        }
        var lines = input.jsonLines.makeAsyncIterator()
        guard let ticket = await lines.next(), let line = await lines.next() else { return }
        let message = try JSONDecoder().decode(Value.self, from: line).objectValue
        let request = Request(arguments: arguments, ticket: String(decoding: ticket, as: UTF8.self), content: message?["message"]?.objectValue?["content"]?.arrayValue ?? [])
        func write(_ line: String) { try? output.write(contentsOf: Data((line + "\n").utf8)) }
        func event(_ event: String) { write(#"{"type":"stream_event","event":\#(event),"parent_tool_use_id":null}"#) }

        _ = try await ask(request, #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#)
        let offered = try await ask(request, #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#)?["tools"]?.arrayValue ?? []
        let isForm = offered.compactMap { $0.objectValue?["name"]?.stringValue } == [ClaudeCode.form]
        let acts: [Act] = lock.withLock {
            if isForm {
                formsReceived.append(request)
                return forms.isEmpty ? [.fails(code: "overloaded", message: "Busy")] : forms.removeFirst()
            }
            received.append(request)
            listed.append(offered)
            return answers.isEmpty ? [.dies] : answers.removeFirst()
        }
        write(#"{"type":"system","subtype":"init","tools":["WebSearch"]}"#)
        for act in acts {
            switch act {
            case .says(let pieces):
                event(#"{"type":"message_start"}"#)
                event(#"{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#)
                for piece in pieces { event(#"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":\#(Self.json(piece))}}"#) }
                write(#"{"type":"assistant","message":{"content":[{"type":"text","text":\#(Self.json(pieces.joined()))}]},"parent_tool_use_id":null}"#)
                event(#"{"type":"message_stop"}"#)
            case .uses(let calls):
                event(#"{"type":"message_start"}"#)
                for (index, call) in calls.enumerated() {
                    write(#"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t\#(index)","name":"mcp__juneth__\#(call.name)","input":\#(call.input)}]},"parent_tool_use_id":null}"#)
                }
                event(#"{"type":"message_stop"}"#)
                for call in calls {
                    let result = try await ask(request, #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"\#(call.name)","arguments":\#(call.input)}}"#)
                    let text = result?["content"]?.arrayValue?.first?.objectValue?["text"]?.stringValue ?? ""
                    lock.withLock { given.append((call.name, text, result?["isError"]?.boolValue ?? true)) }
                }
            case .searches(let found):
                write(#"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"s1","name":"WebSearch","input":{"query":"x"}}]},"parent_tool_use_id":null}"#)
                write(#"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"s1","content":\#(Self.json(found))}]},"parent_tool_use_id":null}"#)
            case .limit(let date):
                write(#"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":\#(date),"rateLimitType":"five_hour"}}"#)
            case .fails(let code, let message):
                write(#"{"type":"assistant","error":"\#(code)","message":{"model":"<synthetic>","content":[{"type":"text","text":\#(Self.json(message))}]},"parent_tool_use_id":null}"#)
                return write(#"{"type":"result","subtype":"success","is_error":true,"result":\#(Self.json(message))}"#)
            case .writes(let line): write(line)
            case .waits:
                // Its end is closed when the app has had enough.
                while await lines.next() != nil {}
                return lock.withLock { stops += 1 }
            case .dies: return
            }
        }
        write(#"{"type":"result","subtype":"success","is_error":false,"result":""}"#)
    }

    /// One request to the app, as an MCP client makes it.
    private func ask(_ request: Request, _ body: String) async throws -> [String: Value]? {
        let (_, data) = try await Self.send(port: request.arguments[2], ticket: request.ticket, body)
        return try JSONDecoder().decode(Value.self, from: data).objectValue?["result"]?.objectValue
    }

    static func send(port: String, ticket: String?, method: String = "POST", _ body: String) async throws -> (Int, Data) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/mcp")!)
        request.httpMethod = method
        if method == "POST" { request.httpBody = Data(body.utf8) }
        if let ticket { request.setValue("Bearer \(ticket)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    private static func json(_ text: String) -> String { String(decoding: try! JSONEncoder().encode(text), as: UTF8.self) }
}
