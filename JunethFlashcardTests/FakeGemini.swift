import AppKit
import Foundation
import MCP
import SwiftUI
import Testing
@testable import JunethFlashcard

/// Stands in for Gemini, so nothing goes over the network. It answers in the form that Gemini's documentation gives.
nonisolated final class FakeGemini: @unchecked Sendable {
    struct Reply {
        var status = 200
        /// Sent one after the other.
        var chunks: [String]
        /// Before each of them.
        var pause: Duration = .zero
        var error: URLError?

        static func failing(_ status: Int, _ message: String) -> Reply {
            Reply(status: status, chunks: [#"{"error":{"code":\#(status),"message":"\#(message)","status":"X"}}"#])
        }

        /// An answer in these pieces, after a thought.
        static func says(_ pieces: String..., usage: String = #""total_input_tokens":1000,"total_cached_tokens":0,"total_output_tokens":100,"total_thought_tokens":100"#, pause: Duration = .zero) -> Reply {
            var events = [
                #"{"interaction":{"id":"v1","status":"in_progress"},"event_type":"interaction.created"}"#,
                #"{"index":0,"step":{"signature":"","type":"thought"},"event_type":"step.start"}"#,
                #"{"index":0,"delta":{"signature":"SIGNED","type":"thought_signature"},"event_type":"step.delta"}"#,
                #"{"index":0,"event_type":"step.stop"}"#,
                #"{"index":1,"step":{"type":"model_output"},"event_type":"step.start"}"#
            ]
            events += pieces.map { #"{"index":1,"delta":{"text":\#(json($0)),"type":"text"},"event_type":"step.delta"}"# }
            events += [#"{"index":1,"event_type":"step.stop"}"#, done("completed", usage)]
            return Reply(chunks: events.map(event) + ["event: done\ndata: [DONE]\n\n"], pause: pause)
        }

        /// Asks for some of the app's tools.
        static func calls(_ calls: (name: String, arguments: String)..., saying text: String? = nil) -> Reply {
            var events = [#"{"index":0,"step":{"signature":"SIGNED","type":"thought"},"event_type":"step.start"}"#, #"{"index":0,"event_type":"step.stop"}"#]
            if let text { events.append(#"{"index":1,"step":{"type":"model_output","content":[{"type":"text","text":\#(json(text))}]},"event_type":"step.start"}"#) }
            for (index, call) in calls.enumerated() {
                let place = index + 2, half = call.arguments.index(call.arguments.startIndex, offsetBy: call.arguments.count / 2)
                events += [
                    #"{"index":\#(place),"step":{"id":"call\#(index)","type":"function_call","name":"\#(call.name)","arguments":{}},"event_type":"step.start"}"#,
                    #"{"index":\#(place),"delta":{"arguments":\#(json(String(call.arguments[..<half]))),"type":"arguments_delta"},"event_type":"step.delta"}"#,
                    #"{"index":\#(place),"delta":{"arguments":\#(json(String(call.arguments[half...]))),"type":"arguments_delta"},"event_type":"step.delta"}"#,
                    #"{"index":\#(place),"event_type":"step.stop"}"#
                ]
            }
            events.append(done("requires_action", #""total_input_tokens":1000,"total_output_tokens":50"#))
            return Reply(chunks: events.map(event))
        }

        static func raw(_ events: [String]) -> Reply { Reply(chunks: events.map(event)) }

        private static func done(_ status: String, _ usage: String) -> String {
            #"{"interaction":{"id":"v1","status":"\#(status)","usage":{\#(usage)}},"event_type":"interaction.completed"}"#
        }

        private static func event(_ json: String) -> String { "event: x\ndata: \(json)\n\n" }
        private static func json(_ text: String) -> String { String(decoding: try! JSONEncoder().encode(text), as: UTF8.self) }
    }

    struct Request {
        let headers: [String: String]
        let address: URL
        let body: Value

        var steps: [Value] { body.objectValue?["input"]?.arrayValue ?? [] }
        var tools: [Value] { body.objectValue?["tools"]?.arrayValue ?? [] }
        /// Everything written in what the learner and the app sent, in order.
        var said: [String] {
            steps.filter { $0.objectValue?["type"] == "user_input" }.flatMap { $0.objectValue?["content"]?.arrayValue ?? [] }
                .compactMap { $0.objectValue?["text"]?.stringValue }
        }
        /// What the app's tools gave back, by the tool.
        var results: [(name: String, text: String, isError: Bool)] {
            steps.compactMap(\.objectValue).filter { $0["type"] == "function_result" }.map { step in
                let text = step["result"]?.arrayValue?.compactMap { $0.objectValue?["text"]?.stringValue }.joined() ?? step["result"]?.stringValue ?? ""
                return (step["name"]?.stringValue ?? "", text, step["is_error"]?.boolValue ?? false)
            }
        }
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private var received: [Request] = []
    // Requests that ask for a form are for prerequisites. They have replies of their own, as they come before the tutor's.
    private var forms: [Reply] = []
    private var formsReceived: [Request] = []
    private let host = "\(UUID().uuidString.lowercased()).test"

    /// - Parameter replies: One for each request, in order. After the last, it's busy.
    init(_ replies: Reply...) {
        self.replies = replies
        FakeServer.lock.withLock { FakeServer.servers[host] = .init(server: self) }
    }

    deinit { FakeServer.lock.withLock { FakeServer.servers[host] = nil } }

    var requests: [Request] { lock.withLock { received } }
    func add(_ reply: Reply) { lock.withLock { replies.append(reply) } }
    /// Those for prerequisites. Without a reply for them, it's busy, and the tutor does it itself.
    var formRequests: [Request] { lock.withLock { formsReceived } }
    func addForm(_ reply: Reply) { lock.withLock { forms.append(reply) } }

    var gemini: Gemini {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServer.self]
        return Gemini(session: URLSession(configuration: configuration), address: URL(string: "https://\(host)/interactions")!)
    }

    fileprivate func answer(_ request: Request) -> Reply {
        lock.withLock {
            if request.body.objectValue?["response_format"] != nil {
                formsReceived.append(request)
                return forms.isEmpty ? .failing(503, "Busy") : forms.removeFirst()
            }
            received.append(request)
            return replies.isEmpty ? .failing(503, "Busy") : replies.removeFirst()
        }
    }
}

private nonisolated final class FakeServer: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var servers: [String: Unowned] = [:]
    private var sending: Task<Void, Never>?

    struct Unowned { weak var server: FakeGemini? }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let server = Self.lock.withLock({ Self.servers[url.host() ?? ""]?.server }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var bytes = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&bytes, maxLength: bytes.count), count > 0 { body.append(contentsOf: bytes[..<count]) }
            stream.close()
        }
        let reply = server.answer(.init(headers: request.allHTTPHeaderFields ?? [:], address: url, body: (try? JSONDecoder().decode(Value.self, from: body)) ?? .null))
        nonisolated(unsafe) let this = self
        sending = Task.detached {
            if let error = reply.error { this.client?.urlProtocol(this, didFailWithError: error); return }
            let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            this.client?.urlProtocol(this, didReceive: response, cacheStoragePolicy: .notAllowed)
            for chunk in reply.chunks {
                if reply.pause > .zero { try? await Task.sleep(for: reply.pause) }
                if Task.isCancelled { return }
                this.client?.urlProtocol(this, didLoad: Data(chunk.utf8))
            }
            this.client?.urlProtocolDidFinishLoading(this)
        }
    }

    override func stopLoading() { sending?.cancel() }
}

/// A tutor with a fake Gemini, a key and settings of its own, and a clock that can be moved.
@MainActor
final class TutorKit {
    final class Clock { var now = Date.now }

    let server: FakeGemini
    let store: LibraryStore
    let key: TutorKey
    let clock = Clock()
    let settings: UserDefaults
    private(set) var tutor: Tutor
    /// Never the real one, as that's the user's.
    let board = NSPasteboard.withUniqueName()
    private let suite = "tutor-\(UUID().uuidString)"

    static let secret = "a-made-up-test-key-9876"

    private let duplicates: DuplicateFinder
    private let videoExists: (Video) async -> Bool
    private(set) var craft: Craft
    private let claude: ClaudeCode

    init(
        _ server: FakeGemini, store: LibraryStore = LibraryStore(fileURL: nil), hasKey: Bool = true,
        duplicates: DuplicateFinder = .init(isAvailable: { true }, pick: { _, _ in nil }, isSame: { _, _ in false }),
        videoExists: @escaping (Video) async -> Bool = { _ in false }, craft: ((UserDefaults) -> Craft)? = nil,
        claude: ClaudeCode = .none
    ) throws {
        (self.server, self.store, self.duplicates, self.videoExists) = (server, store, duplicates, videoExists)
        self.claude = claude
        settings = UserDefaults(suiteName: suite)!
        key = TutorKey(service: suite)
        if hasKey { try key.save(Self.secret) }
        let clock = clock
        self.craft = craft?(settings) ?? Craft(keychain: TutorKey(service: "\(suite).craft"), settings: settings, browse: { _ in })
        tutor = Tutor(store: store, key: key, settings: settings, gemini: server.gemini, claude: claude, craft: self.craft, duplicates: duplicates, videoExists: videoExists, now: { clock.now })
        tutor.board = board
    }

    isolated deinit {
        try? key.remove()
        board.releaseGlobally()
        UserDefaults().removePersistentDomain(forName: suite)
    }

    /// As after quitting and opening the app.
    func reopen() {
        let clock = clock
        tutor = Tutor(store: store, key: key, settings: settings, gemini: server.gemini, claude: claude, craft: craft, duplicates: duplicates, videoExists: videoExists, now: { clock.now })
        tutor.board = board
    }

    /// Asks in the open chat, and waits for the answer.
    func ask(_ text: String, hasSeenAnswer: Bool = false) async {
        tutor.conversation.draft = text
        tutor.conversation.send(hasSeenAnswer: hasSeenAnswer)
        await settle()
    }

    func settle() async {
        for _ in 0..<200 where tutor.conversation.isAnswering { try? await Task.sleep(for: .milliseconds(20)) }
    }

    var answers: [String] { tutor.conversation.chat.messages.filter { $0.sender == .tutor }.map(\.text) }
}

/// Draws a view to an image, to be looked at. Run the tests with `TEST_RUNNER_SNAPSHOTS=1` and each is printed too.
@MainActor
enum Snapshot {
    static func draw(_ view: some View, _ size: CGSize, _ scheme: ColorScheme, name: String, wait: Duration = .milliseconds(500)) async throws -> NSBitmapImageRep {
        FontLibrary.registerBundledFonts()
        let window = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height).preferredColorScheme(scheme))
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: wait)
        return try draw(window, name: "\(name)-\(scheme == .dark ? "dark" : "light")")
    }

    static func draw(_ window: NSWindow, name: String) throws -> NSBitmapImageRep {
        let view = try #require(window.contentView), image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        if ProcessInfo.processInfo.environment["SNAPSHOTS"] != nil, let png = image.representation(using: .png, properties: [:]) {
            print("SNAPSHOT \(name) \(png.base64EncodedString())")
        }
        return image
    }
}

extension NSBitmapImageRep {
    /// How many different colours there are in a sample of it. An empty view has only one or two.
    var colors: Int {
        var seen: Set<String> = []
        for x in stride(from: 0, to: pixelsWide, by: 7) {
            for y in stride(from: 0, to: pixelsHigh, by: 7) {
                if let color = colorAt(x: x, y: y) { seen.insert("\(Int(color.redComponent * 32)),\(Int(color.greenComponent * 32)),\(Int(color.blueComponent * 32))") }
            }
        }
        return seen.count
    }
}

extension Conversation {
    /// As while studying, with every answer seen or none.
    func send(hasSeenAnswer: Bool) { send { _ in hasSeenAnswer } }
}
