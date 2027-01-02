import Foundation
import MCP

/// Asks Claude through the learner's own Claude Code, so it goes by their Claude plan. The app is sandboxed and can't start
/// it, but macOS lets it run `scripts/claude.sh` if the learner has put that in its Application Scripts folder. Without
/// it, there's no Claude in the app.
nonisolated struct ClaudeCode: Sendable {
    struct Request: Sendable {
        /// What Claude Code calls it: sonnet or opus.
        var model: String
        var instructions: String
        /// Text and images, in the form of Claude's own messages.
        var content: [Value]
        /// As they're described to Gemini.
        var tools: [Value]
        /// `nil` for what's usual for the model.
        var effort: ThinkingLevel?
    }

    /// What Claude Code says about a model.
    struct Model: Codable, Hashable, Sendable {
        /// The model that its name stands for now, such as `claude-opus-5-6`.
        var id: String
        /// The levels of effort it takes.
        var levels: [ThinkingLevel]
    }

    /// In tokens.
    struct Usage: Hashable, Sendable {
        var input = 0
        var output = 0
        /// What the API would charge for it, in dollars. Only known at the end.
        var cost: Double?
    }

    enum Event: Sendable {
        /// More of the answer.
        case text(String)
        /// A new message, which can ask for tools.
        case started
        /// The model that's really answering.
        case model(String)
        /// What the answer has taken so far.
        case used(Usage)
        /// It wants to use one of the app's tools, which comes to the app by another way.
        case wants(ToolCall)
        /// It has asked for everything it wants for now.
        case asked
        case searching
        /// What a web search gave.
        case found(String)
        case finished(isCutShort: Bool)
    }

    enum Failure: LocalizedError, Hashable {
        case notSetUp, turnedOff, notInstalled, signedOut, modelNotInPlan, offline, busy, cutOff, tooLong
        case usedUp(until: Date?)
        case video
        case other(String)

        var errorDescription: String? {
            switch self {
            case .notSetUp: "Claude isn't set up on this Mac."
            case .turnedOff: "Claude is off. You can turn it on in the settings."
            case .notInstalled: "Claude Code isn't installed on this Mac."
            case .signedOut: "Claude Code is signed out. Open Terminal, write “claude” and sign in, then try again."
            case .modelNotInPlan: "Your Claude plan doesn't have this model. Write / to choose another."
            case .offline: "Claude can't be reached. Check your internet connection."
            case .busy: "Claude is busy or not answering. Try again in a moment."
            case .cutOff: "Claude Code stopped before it had answered. Try again."
            case .tooLong: "Claude couldn't finish this. Try asking for less at once."
            case .usedUp(let date): "You've used up your Claude plan for now." + (date.map { " It resets \(Self.text($0))." } ?? "")
            case .video: "Only Gemini can watch videos."
            case .other(let message): message
            }
        }

        private static func text(_ date: Date) -> String {
            let time = date.formatted(date: .omitted, time: .shortened)
            return Calendar.current.isDateInToday(date) ? "at \(time)" : "on \(date.formatted(.dateTime.weekday(.wide).day().month(.wide))) at \(time)"
        }
    }

    /// Whether the script is there.
    var isInPlace: @Sendable () -> Bool
    /// Runs it with these arguments, reading from one end and writing to the other, and comes back once it's done.
    var run: @Sendable (_ arguments: [String], _ input: FileHandle, _ output: FileHandle) async throws -> Void

    // MARK: The script

    static let scriptName = "claude.sh"

    private static var script: URL? {
        try? FileManager.default.url(for: .applicationScriptsDirectory, in: .userDomainMask, appropriateFor: nil, create: false).appending(path: scriptName)
    }

    static let standard = ClaudeCode {
        script.map { FileManager.default.isExecutableFile(atPath: $0.path) } ?? false
    } run: { arguments, input, output in
        guard let script else { throw Failure.notSetUp }
        let task = try NSUserUnixTask(url: script)
        (task.standardInput, task.standardOutput) = (input, output)
        // How it ended says less than what it wrote.
        try? await task.execute(withArguments: arguments)
    }

    /// As in the tests and the app on any other Mac.
    static let none = ClaudeCode { false } run: { _, _, _ in throw Failure.notSetUp }

    // MARK: Asking

    /// What `sonnet` and `opus` stand for now, by those names. It asks no model anything, so it takes nothing from the plan.
    /// Empty with a copy of the script from before it could ask.
    func models() async -> [String: Model] {
        guard isInPlace() else { return [:] }
        let input = Pipe(), output = Pipe()
        try? input.fileHandleForWriting.close()
        let running = Task.detached { [run] in
            defer { try? output.fileHandleForWriting.close() }
            try await run(["models"], input.fileHandleForReading, output.fileHandleForWriting)
        }
        var models: [String: Model] = [:]
        for await line in output.fileHandleForReading.jsonLines {
            let reply = (try? JSONDecoder().decode(Value.self, from: line))?.objectValue?["response"]?.objectValue?["response"]?.objectValue
            for model in reply?["models"]?.arrayValue?.compactMap(\.objectValue) ?? [] {
                guard let name = model["value"]?.stringValue, let id = model["resolvedModel"]?.stringValue else { continue }
                models[name] = Model(id: id, levels: (model["supportedEffortLevels"]?.arrayValue ?? []).compactMap { $0.stringValue.flatMap(ThinkingLevel.init) })
            }
        }
        _ = try? await running.value
        return models
    }

    /// Asks, and passes on the answer as it's written. Ending the task that reads it stops Claude Code too.
    /// - Parameter use: Runs one of the app's tools.
    func answer(_ request: Request, use: @escaping @Sendable (ToolCall) async -> ToolReply) -> AsyncThrowingStream<Event, any Error> {
        AsyncThrowingStream { stream in
            let task = Task.detached {
                do {
                    try await read(request, use: use) { stream.yield($0) }
                    stream.finish()
                } catch {
                    stream.finish(throwing: error)
                }
            }
            stream.onTermination = { _ in task.cancel() }
        }
    }

    /// Asks for something in a certain form, which is how the one tool it's given has to be filled in.
    /// - Parameter content: As in a step of the chat, but written by the app.
    func fill<Answer: Decodable>(_ form: Value, model: String, instructions: String, content: [Value], picture: (String) -> (data: Data, type: String)?) async throws -> Answer {
        func read(_ call: ToolCall) -> Answer? {
            guard let data = try? JSONEncoder().encode(Value.object(call.arguments)) else { return nil }
            return try? JSONDecoder().decode(Answer.self, from: data)
        }
        let request = Request(
            model: model, instructions: "\(instructions)\n\nGive your answer by calling the tool \(Self.form) once. Don't search the web, and write nothing else.",
            content: content.compactMap { ClaudeSteps.part($0, picture: picture) },
            tools: [["type": "function", "name": .string(Self.form), "description": "Takes your answer.", "parameters": form]]
        )
        let answers = answer(request) { call in
            // If it does fit, Claude has been stopped by now.
            ToolReply(text: "This doesn't fit the form. Fill in everything it asks for, and call the tool again.", isError: true)
        }
        for try await case .wants(let call) in answers where call.tool == Self.form {
            // There's nothing more to wait for, and ending this stops Claude Code.
            if let answer = read(call) { return answer }
        }
        try Task.checkCancellation()
        throw Failure.cutOff
    }

    static let form = "answer"

    private func read(_ request: Request, use: @escaping @Sendable (ToolCall) async -> ToolReply, pass: (Event) -> Void) async throws {
        guard isInPlace() else { throw Failure.notSetUp }
        let door = try await ToolDoor(tools: request.tools, run: use)
        defer { door.close() }
        let input = Pipe(), output = Pipe()
        let line = Line(input.fileHandleForWriting)
        let message: Value = ["type": "user", "message": ["role": "user", "content": .array(request.content)], "parent_tool_use_id": .null]
        line.send(Data("\(door.ticket)\n".utf8) + (try JSONEncoder().encode(message)) + Data("\n".utf8))

        let running = Task.detached { [run] in
            // Once the script is done, there's nothing more to read.
            defer { try? output.fileHandleForWriting.close() }
            try await run([request.model, request.instructions, "\(door.port)"] + (request.effort.map { [$0.rawValue] } ?? []), input.fileHandleForReading, output.fileHandleForWriting)
        }
        // The script stops Claude Code when this end is closed.
        defer { line.close() }
        try await withTaskCancellationHandler {
            var reader = Reader()
            for await line in output.fileHandleForReading.jsonLines {
                guard let event = try? JSONDecoder().decode(Value.self, from: line) else { continue }
                try reader.take(event, pass: pass)
                if reader.isDone { return }
            }
            try Task.checkCancellation()
            try await running.value
            throw Failure.cutOff
        } onCancel: {
            line.close()
        }
    }

    /// The app's end of what the script reads.
    private final class Line: @unchecked Sendable {
        private let handle: FileHandle
        /// Closing waits until everything is written, or the script has gone.
        private let queue = DispatchQueue(label: "me.abdul.tajnim.JunethFlashcard.claude")

        init(_ handle: FileHandle) {
            self.handle = handle
            // Writing to a script that has gone gives an error instead of ending the app.
            _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
        }

        func send(_ data: Data) { queue.async { [handle] in try? handle.write(contentsOf: data) } }
        func close() { queue.async { [handle] in try? handle.close() } }
    }
}

nonisolated extension FileHandle {
    /// Each line as it comes. Not by way of `bytes`, which reads one file at a time in the whole app, so that two chats
    /// would wait for each other, nor as lines of text, which also end at letters that can be inside the JSON.
    var jsonLines: AsyncStream<Data> {
        AsyncStream { stream in
            nonisolated(unsafe) var rest = Data()
            readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty else {
                    handle.readabilityHandler = nil
                    return stream.finish()
                }
                var parts = (rest + data).split(separator: 0x0A, omittingEmptySubsequences: false)
                rest = Data(parts.removeLast())
                for part in parts where !part.isEmpty { stream.yield(Data(part)) }
            }
            stream.onTermination = { [weak self] _ in self?.readabilityHandler = nil }
        }
    }
}

// MARK: - Reading the answer

nonisolated extension ClaudeCode {
    /// Makes sense of the lines Claude Code writes.
    struct Reader {
        private(set) var isDone = false
        private var hasSpoken = false
        private var isCutShort = false
        private var problem: Failure?
        private var resetsOn: Date?
        /// What its messages have taken, without the one it's writing.
        private var used = Usage()
        private var writing = Usage()
        /// Which of its searches are still going.
        private var searches: Set<String> = []

        private static let server = "mcp__juneth__"

        mutating func take(_ line: Value, pass: (Event) -> Void) throws {
            guard let line = line.objectValue, line["parent_tool_use_id"]?.stringValue == nil else { return }
            switch line["type"]?.stringValue {
            case "stream_event": if let event = line["event"]?.objectValue { take(event: event, pass) }
            case "assistant": take(message: line, pass)
            case "user": take(results: line, pass)
            case "rate_limit_event":
                let limit = line["rate_limit_info"]?.objectValue
                if limit?["status"] == "rejected" { resetsOn = limit?["resetsAt"]?.numberValue.map(Date.init(timeIntervalSince1970:)) }
            case "result":
                isDone = true
                if let usage = line["usage"]?.objectValue, let cost = line["total_cost_usd"]?.numberValue {
                    var whole = Self.usage(usage)
                    whole.cost = cost
                    pass(.used(whole))
                }
                if line["subtype"] == "error_max_turns" { throw Failure.tooLong }
                guard line["is_error"]?.boolValue == true else { return pass(.finished(isCutShort: isCutShort)) }
                throw problem ?? failure(nil, line["result"]?.stringValue ?? line["errors"]?.arrayValue?.compactMap(\.stringValue).joined(separator: " ") ?? "")
            case "juneth": throw line["error"] == "not installed" ? Failure.notInstalled : Failure.cutOff
            default: break
            }
        }

        private mutating func take(event: [String: Value], _ pass: (Event) -> Void) {
            switch event["type"]?.stringValue {
            case "message_start":
                if let model = event["message"]?.objectValue?["model"]?.stringValue, model.hasPrefix("claude-") { pass(.model(model)) }
                if let usage = event["message"]?.objectValue?["usage"]?.objectValue {
                    (used.input, used.output) = (used.input + writing.input, used.output + writing.output)
                    writing = Self.usage(usage)
                    pass(.used(soFar))
                }
                pass(.started)
            case "message_stop": pass(.asked)
            case "content_block_start":
                let block = event["content_block"]?.objectValue
                // What it says after using a tool is a paragraph of its own.
                if block?["type"] == "text", hasSpoken { pass(.text("\n\n")) }
            case "content_block_delta":
                guard let text = event["delta"]?.objectValue, text["type"] == "text_delta", let words = text["text"]?.stringValue, !words.isEmpty else { return }
                hasSpoken = true
                pass(.text(words))
            case "message_delta":
                if event["delta"]?.objectValue?["stop_reason"] == "max_tokens" { isCutShort = true }
                if let count = event["usage"]?.objectValue?["output_tokens"]?.intValue {
                    writing.output = count
                    pass(.used(soFar))
                }
            default: break
            }
        }

        private var soFar: Usage { Usage(input: used.input + writing.input, output: used.output + writing.output) }

        /// Claude counts what it had read before apart from the rest.
        private static func usage(_ counts: [String: Value]) -> Usage {
            func count(_ name: String) -> Int { counts[name]?.intValue ?? 0 }
            return Usage(input: count("input_tokens") + count("cache_creation_input_tokens") + count("cache_read_input_tokens"), output: count("output_tokens"))
        }

        private mutating func take(message line: [String: Value], _ pass: (Event) -> Void) {
            let blocks = (line["message"]?.objectValue?["content"]?.arrayValue ?? []).compactMap(\.objectValue)
            if let error = line["error"]?.stringValue {
                problem = failure(error, blocks.compactMap { $0["text"]?.stringValue }.joined(separator: " "))
            }
            for block in blocks where block["type"] == "tool_use" {
                let name = block["name"]?.stringValue ?? ""
                if name.hasPrefix(Self.server) {
                    pass(.wants(ToolCall(tool: String(name.dropFirst(Self.server.count)), arguments: block["input"]?.objectValue ?? [:])))
                } else if name == "WebSearch" {
                    if let id = block["id"]?.stringValue { searches.insert(id) }
                    pass(.searching)
                }
            }
        }

        private mutating func take(results line: [String: Value], _ pass: (Event) -> Void) {
            for block in (line["message"]?.objectValue?["content"]?.arrayValue ?? []).compactMap(\.objectValue) {
                guard let id = block["tool_use_id"]?.stringValue, searches.remove(id) != nil else { continue }
                let parts = block["content"]?.arrayValue?.compactMap { $0.objectValue?["text"]?.stringValue }.joined(separator: "\n")
                if let text = block["content"]?.stringValue ?? parts { pass(.found(text)) }
            }
        }

        private func failure(_ code: String?, _ message: String) -> Failure {
            func says(_ words: String...) -> Bool { words.contains { message.localizedCaseInsensitiveContains($0) } }
            switch code {
            case "authentication_failed", "oauth_org_not_allowed": return .signedOut
            case "model_not_found": return .modelNotInPlan
            case "overloaded": return .busy
            case "server_error": return says("connect", "internet") ? .offline : .busy
            default: break
            }
            if says("not logged in", "login expired", "/login"), !says("not available with") { return .signedOut }
            if says("not available with") { return .modelNotInPlan }
            if resetsOn != nil || says("hit your", "usage limit") { return .usedUp(until: resetsOn) }
            if says("unable to connect", "internet", "can't reach", "connection refused", "timed out") { return .offline }
            if code == "rate_limit" { return .busy }
            return message.isEmpty ? .cutOff : .other("Claude Code says: \(message)")
        }
    }
}

private nonisolated extension Value {
    var numberValue: Double? { doubleValue ?? intValue.map(Double.init) }
}

// MARK: - What was said before

/// A chat keeps what was said in the form that Gemini needs, so what Claude says is a step of its own kind in it. Each
/// of them is told in words what the other one did.
nonisolated enum ClaudeSteps {
    /// More than this of what a tool gave back is cut off, once the answer is done.
    private static let longest = 12_000

    /// One of Claude's answers, with the tools it used for it.
    static func step(_ text: String, tools: [Value], isWhole: Bool = true) -> Value {
        ["type": "claude", "text": .string(text), "tools": .array(tools), "is_whole": .bool(isWhole)]
    }

    /// What it did with one of the app's tools.
    static func tool(_ call: ToolCall, _ reply: ToolReply) -> Value {
        let text = reply.text.count > longest ? reply.text.prefix(longest) + "… (The rest was left out.)" : reply.text
        return ["name": .string(call.tool), "arguments": .object(call.arguments), "result": .string(text), "is_error": .bool(reply.isError)]
    }

    /// The steps with Claude's answers in words. Gemini refuses any of its own kind that it didn't write itself.
    static func forGemini(_ steps: [Value]) -> [Value] {
        steps.map { step in
            guard let fields = step.objectValue, fields["type"] == "claude" else { return step }
            let used = tools(fields), text = fields["text"]?.stringValue ?? ""
            var lines: [String] = []
            if !used.isEmpty { lines.append("The tutor used these tools:\n\(used)") }
            if !text.isEmpty { lines.append("The tutor answered:\n\(text)") }
            if fields["is_whole"] == false { lines.append("Then something went wrong. Go on from there, and don't do anything twice.") }
            return Gemini.input([Gemini.text("<app>\n\(lines.joined(separator: "\n"))\n</app>")])
        }
    }

    /// The whole chat as one message. Claude Code takes only what the learner says, so each part says whose it is.
    /// - Parameter picture: Finds an image by the name of its file.
    static func content(_ steps: [Value], picture: (String) -> (data: Data, type: String)?) -> [Value] {
        steps.compactMap(\.objectValue).flatMap { step -> [Value] in
            switch step["type"]?.stringValue {
            case "user_input":
                return (step["content"]?.arrayValue ?? []).compactMap { part in
                    guard let text = part.objectValue?["text"]?.stringValue, !text.hasPrefix("<app>") else { return Self.part(part, picture: picture) }
                    return Self.text("<learner>\n\(text)\n</learner>")
                }
            case "model_output":
                let text = (step["content"]?.arrayValue ?? []).compactMap { $0.objectValue?["text"]?.stringValue }.joined()
                return text.isEmpty ? [] : [Self.text("<tutor>\n\(text)\n</tutor>")]
            case "function_call":
                return [Self.text("<tool>\n\(step["name"]?.stringValue ?? "") \(json(step["arguments"] ?? [:]))\n</tool>")]
            case "function_result":
                let text = (step["result"]?.arrayValue ?? []).compactMap { $0.objectValue?["text"]?.stringValue }.joined()
                return [Self.text("<tool>\n\(step["name"]?.stringValue ?? "") gave: \(text)\n</tool>")]
            case "claude":
                let used = tools(step), text = step["text"]?.stringValue ?? ""
                return (used.isEmpty ? [] : [Self.text("<tool>\n\(used)\n</tool>")]) + (text.isEmpty ? [] : [Self.text("<tutor>\n\(text)\n</tutor>")])
                    + (step["is_whole"] == false ? [Self.text("<app>\nThen something went wrong. Go on from there, and don't do anything twice.\n</app>")] : [])
            default: return []
            }
        }
    }

    /// One part of a message, in Claude's form. `nil` for an image whose file is gone.
    static func part(_ part: Value, picture: (String) -> (data: Data, type: String)?) -> Value? {
        guard let part = part.objectValue else { return nil }
        switch part["type"]?.stringValue {
        case "text": return text(part["text"]?.stringValue ?? "")
        case "image":
            guard let image = part["file"]?.stringValue.flatMap(picture) else { return nil }
            return ["type": "image", "source": ["type": "base64", "media_type": .string(image.type), "data": .string(image.data.base64EncodedString())]]
        case "video": return text("<app>\nThey sent a video that you can't watch: \(part["uri"]?.stringValue ?? "")\n</app>")
        default: return nil
        }
    }

    private static func tools(_ step: [String: Value]) -> String {
        (step["tools"]?.arrayValue ?? []).compactMap(\.objectValue).map { tool in
            "\(tool["name"]?.stringValue ?? "") \(json(tool["arguments"] ?? [:])) gave: \(tool["result"]?.stringValue ?? "")"
        }.joined(separator: "\n")
    }

    private static func text(_ text: String) -> Value { ["type": "text", "text": .string(text)] }

    private static func json(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
