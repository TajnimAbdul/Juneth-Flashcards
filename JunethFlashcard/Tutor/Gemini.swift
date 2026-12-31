import Foundation
import MCP

/// Talks to Gemini through its Interactions API. Nothing is kept on Google's side: every request has the whole
/// conversation in it, as a list of steps, and what comes back is added to that list exactly as it came.
nonisolated struct Gemini: Sendable {
    struct Request: Sendable {
        var model: String
        var instructions: String
        var steps: [Value]
        var tools: [Value] = []
        /// The form its answer has to have, as a JSON schema.
        var form: Value?
        /// How much it thinks first: minimal, low, medium, high or xhigh. `nil` for what's usual for the model.
        var thinking: String?

        /// About how many tokens it is. Videos aren't in it, as the app doesn't know how long they are.
        var size: Int { (instructions.count + Self.letters(in: .array(steps + tools))) / 4 }

        /// A picture counts as about 1,100 tokens, however large its data is.
        private static func letters(in value: Value) -> Int {
            switch value {
            case .string(let text): text.count
            case .array(let values): values.reduce(0) { $0 + letters(in: $1) }
            case .object(let fields): fields.reduce(0) { $0 + $1.key.count + ($1.key == "data" ? 4400 : letters(in: $1.value)) }
            default: 1
            }
        }
    }

    /// Everything the model did in answer to one request.
    struct Turn: Sendable {
        var steps: [Value] = []
        var usage = Usage()
        /// It ran out of room before it was finished.
        var isCutShort = false
        /// What Google calls the model that answered, if it says.
        var model: String?
    }

    struct Usage: Hashable, Sendable {
        var input = 0
        /// The part of the input that Gemini had just read, and charges less for.
        var cached = 0
        /// What its own tools read, such as a video.
        var toolUse = 0
        var output = 0
        var thought = 0
    }

    enum Event: Sendable {
        /// More of the answer.
        case text(String)
        case finished(Turn)
    }

    enum Failure: LocalizedError, Hashable {
        case keyRefused, limitReached, modelGone, offline, busy, cutOff
        case other(String)

        /// Gemini won't take the request as it is. Trying again wouldn't help, but leaving something out might.
        var isRefusal: Bool {
            switch self {
            case .limitReached, .modelGone, .other: true
            case .keyRefused, .offline, .busy, .cutOff: false
            }
        }

        var errorDescription: String? {
            switch self {
            case .keyRefused: "Gemini didn't accept your API key. Check it in the settings."
            case .limitReached: "You've reached Gemini's limit for now. Wait a minute, then try again."
            case .modelGone: "This model isn't available for your key. Choose another one in the settings."
            case .offline: "There's no internet connection."
            case .busy: "Gemini is busy or not answering. Try again in a moment."
            case .cutOff: "The answer was cut off. Try again."
            case .other(let message): message
            }
        }
    }

    var session = URLSession.shared
    var address = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!
    /// The version of the API this was written for.
    private static let revision = "2026-05-20"
    /// It can think for a while before the first word.
    private static let patience: TimeInterval = 300

    /// Asks, and passes on the answer as it's written. Ending the task that reads it stops the answer too.
    func answer(_ request: Request, key: String) -> AsyncThrowingStream<Event, any Error> {
        AsyncThrowingStream { stream in
            let task = Task {
                do {
                    try await read(request, key: key) { stream.yield($0) }
                    stream.finish()
                } catch {
                    stream.finish(throwing: Self.failure(error, key: key))
                }
            }
            stream.onTermination = { _ in task.cancel() }
        }
    }

    private func read(_ request: Request, key: String, pass: (Event) -> Void) async throws {
        let (bytes, response) = try await session.bytes(for: urlRequest(request, key: key))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var body = Data()
            for try await byte in bytes where body.count < 100_000 { body.append(byte) }
            throw Self.failure(status: status, message: Self.message(in: body))
        }
        var reader = Reader()
        for try await line in bytes.lines {
            guard line.hasPrefix("data:"), let event = try? JSONDecoder().decode(Value.self, from: Data(line.dropFirst(5).utf8)) else { continue }
            if let text = try reader.take(event) { pass(.text(text)) }
        }
        guard let turn = reader.turn else { throw Failure.cutOff }
        pass(.finished(turn))
    }

    private func urlRequest(_ request: Request, key: String) throws -> URLRequest {
        var body: [String: Value] = [
            "model": .string(request.model), "system_instruction": .string(request.instructions),
            "input": .array(request.steps), "stream": true, "store": false
        ]
        if !request.tools.isEmpty { body["tools"] = .array(request.tools) }
        if let form = request.form { body["response_format"] = ["type": "text", "mime_type": "application/json", "schema": form] }
        if let thinking = request.thinking { body["generation_config"] = ["thinking_level": .string(thinking)] }
        var result = URLRequest(url: address.appending(queryItems: [URLQueryItem(name: "alt", value: "sse")]))
        result.httpMethod = "POST"
        result.timeoutInterval = Self.patience
        result.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        result.setValue(Self.revision, forHTTPHeaderField: "Api-Revision")
        result.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let encoder = JSONEncoder()
        // In the same order each time, or Gemini wouldn't recognise what it has just read.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        result.httpBody = try encoder.encode(body)
        return result
    }

    // MARK: What went wrong

    private static func message(in body: Data) -> String? {
        let json = try? JSONDecoder().decode(Value.self, from: body)
        // One that fails before it starts can come as a list.
        let error = (json?.arrayValue?.first ?? json)?.objectValue?["error"]?.objectValue
        return error?["message"]?.stringValue
    }

    private static func failure(status: Int, message: String?) -> Failure {
        if status == 401 || status == 403 || (status == 400 && message?.localizedCaseInsensitiveContains("api key") == true) { return .keyRefused }
        return switch status {
        case 404: .modelGone
        case 429: .limitReached
        case 500...: .busy
        default: .other(message ?? "Gemini couldn't answer. Its error was \(status).")
        }
    }

    private static func failure(_ error: any Error, key: String) -> any Error {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return CancellationError() }
        if case .other(let message) = error as? Failure {
            // It shouldn't be in there, but it must never be shown.
            return Failure.other(message.replacingOccurrences(of: key, with: "…"))
        }
        if error is Failure { return error }
        return switch (error as? URLError)?.code {
        case .notConnectedToInternet?, .networkConnectionLost?, .cannotFindHost?, .dnsLookupFailed?: Failure.offline
        case .some: Failure.busy
        case nil: error
        }
    }
}

// MARK: - Reading the answer

private nonisolated extension Gemini {
    /// Puts the steps together from the pieces they arrive in.
    struct Reader {
        private var steps: [Int: [String: Value]] = [:]
        /// A tool's input comes as pieces of JSON.
        private var arguments: [Int: String] = [:]
        private var model: String?
        /// Set once it's all there.
        private(set) var turn: Turn?

        /// Returns what there is to add to the answer.
        mutating func take(_ event: Value) throws -> String? {
            guard let event = event.objectValue else { return nil }
            let index = event["index"]?.intValue ?? 0
            switch event["event_type"]?.stringValue {
            case "interaction.created":
                model = event["interaction"]?.objectValue?["model"]?.stringValue
            case "step.start":
                guard let step = event["step"]?.objectValue else { return nil }
                steps[index] = step
                return step["type"] == "model_output" ? Self.text(of: step) : nil
            case "step.delta":
                return event["delta"]?.objectValue.flatMap { add($0, to: index) }
            case "step.stop":
                close(index)
            case "interaction.completed":
                try finish(event["interaction"]?.objectValue ?? [:])
            case "error":
                let error = event["error"]?.objectValue
                switch error?["code"]?.stringValue {
                case "resource_exhausted"?, "rate_limit_exceeded"?: throw Failure.limitReached
                case "unauthenticated"?, "permission_denied"?: throw Failure.keyRefused
                case "internal"?, "unavailable"?, "deadline_exceeded"?: throw Failure.busy
                default: throw Failure.other(error?["message"]?.stringValue ?? "Gemini couldn't finish its answer.")
                }
            default:
                break
            }
            return nil
        }

        private static func text(of step: [String: Value]) -> String? {
            let text = (step["content"]?.arrayValue ?? []).compactMap { $0.objectValue?["text"]?.stringValue }.joined()
            return text.isEmpty ? nil : text
        }

        private mutating func add(_ delta: [String: Value], to index: Int) -> String? {
            var step = steps[index] ?? [:]
            defer { steps[index] = step }
            switch delta["type"]?.stringValue {
            case "text":
                guard let text = delta["text"]?.stringValue else { return nil }
                Self.changeLastText(of: &step) { $0["text"] = .string(($0["text"]?.stringValue ?? "") + text) }
                return text
            case "text_annotation_delta":
                Self.changeLastText(of: &step) {
                    $0["annotations"] = .array(($0["annotations"]?.arrayValue ?? []) + (delta["annotations"]?.arrayValue ?? []))
                }
            case "thought_summary":
                if let content = delta["content"] { step["summary"] = .array((step["summary"]?.arrayValue ?? []) + [content]) }
            case "thought_signature":
                step["signature"] = delta["signature"]
            case "arguments_delta":
                arguments[index, default: ""] += delta["arguments"]?.stringValue ?? ""
            default:
                // One of Gemini's own tools, whose pieces are whole.
                for (name, value) in delta where name != "type" { step[name] = value }
            }
            return nil
        }

        private static func changeLastText(of step: inout [String: Value], _ change: (inout [String: Value]) -> Void) {
            var content = step["content"]?.arrayValue ?? []
            var last = content.last?.objectValue
            if last?["type"] == "text" { content.removeLast() } else { last = ["type": "text", "text": ""] }
            guard var text = last else { return }
            change(&text)
            step["content"] = .array(content + [.object(text)])
        }

        private mutating func close(_ index: Int) {
            guard let json = arguments.removeValue(forKey: index), !json.isEmpty else { return }
            steps[index]?["arguments"] = (try? JSONDecoder().decode(Value.self, from: Data(json.utf8))) ?? .object([:])
        }

        private mutating func finish(_ interaction: [String: Value]) throws {
            for index in Array(arguments.keys) { close(index) }
            let status = interaction["status"]?.stringValue
            guard status != "failed", status != "cancelled" else { throw Failure.busy }
            let whole = interaction["steps"]?.arrayValue ?? []
            let usage = interaction["usage"]?.objectValue ?? [:]
            func count(_ name: String) -> Int { usage["total_\(name)_tokens"]?.intValue ?? 0 }
            turn = Turn(
                steps: whole.isEmpty ? steps.sorted { $0.key < $1.key }.map { .object($0.value) } : whole,
                usage: Usage(
                    input: count("input"), cached: count("cached"), toolUse: count("tool_use"),
                    output: count("output"), thought: count("thought")
                ),
                isCutShort: status == "incomplete" || status == "requires_continuation",
                model: interaction["model"]?.stringValue ?? model
            )
        }
    }
}

// MARK: - Steps

nonisolated extension Gemini {
    static func input(_ content: [Value]) -> Value { ["type": "user_input", "content": .array(content)] }
    static func text(_ text: String) -> Value { ["type": "text", "text": .string(text)] }
}
