import AppKit
import Foundation
import MCP
import Network
import Observation

/// The learner's notes in Craft, through Craft's own MCP server. The tutor can only read them: tools that could change
/// anything are left out, and refused if they're asked for.
@Observable
final class Craft {
    enum State: Equatable {
        case off, connected
        /// The learner is signing in, in their browser.
        case connecting
        case failed(String)
    }

    private(set) var state: State

    /// Holds the learner's link, which can be a secret in itself, and what signing in gave.
    @ObservationIgnored private let keychain: TutorKey
    @ObservationIgnored private let settings: UserDefaults
    @ObservationIgnored private let configuration: URLSessionConfiguration
    @ObservationIgnored private let browse: @MainActor (URL) -> Void
    @ObservationIgnored private var client: Client?
    @ObservationIgnored private var connecting: Task<Void, Never>?

    /// What the server can do, as it said when it was connected. Not a secret, and keeps the Keychain out of it until a
    /// note is read.
    private struct KnownTool: Codable {
        /// What Gemini calls it.
        var name: String
        var original: String
        var description: String
        var schema: Value
    }

    private struct Saved: Codable {
        var link: URL
        var tokens: [URL: OAuthAccessToken]
    }

    private static let toolsKey = "craftTools"
    /// More than this of a note is cut off.
    private static let longest = 60_000

    init(
        keychain: TutorKey, settings: UserDefaults, configuration: URLSessionConfiguration = HTTPClientTransport.defaultConfiguration,
        browse: @escaping @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) }
    ) {
        (self.keychain, self.settings, self.configuration, self.browse) = (keychain, settings, configuration, browse)
        state = settings.data(forKey: Self.toolsKey) == nil ? .off : .connected
    }

    static let standardKeychain = TutorKey(service: "\(Bundle.main.bundleIdentifier ?? AppInfo.name).craft", label: "Craft connection")

    // MARK: Connecting

    /// Brings up the browser if the server wants the learner to sign in.
    func connect(_ text: String) {
        guard let link = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), link.scheme == "https", link.host() != nil else {
            state = .failed("That isn't a link. Copy the MCP link from Craft, which starts with https.")
            return
        }
        state = .connecting
        connecting = Task {
            do {
                let tools = try await open(Saved(link: link, tokens: [:]), browse: browse)
                try Task.checkCancellation()
                guard !tools.isEmpty else { throw ToolError("It has no tools for reading notes.") }
                settings.set(try JSONEncoder().encode(tools), forKey: Self.toolsKey)
                state = .connected
            } catch {
                await close()
                state = Task.isCancelled ? .off : .failed("Craft couldn't be connected. \(Self.reason(error))")
            }
        }
    }

    func cancel() {
        connecting?.cancel()
        connecting = nil
        if state == .connecting { state = .off }
    }

    /// Forgets the link and the sign-in.
    func disconnect() {
        cancel()
        settings.removeObject(forKey: Self.toolsKey)
        try? keychain.remove()
        state = .off
        Task { await close() }
    }

    private func close() async {
        let old = client
        client = nil
        await old?.disconnect()
    }

    /// - Parameter browse: `nil` when there's no one to sign in, as in the middle of an answer.
    private func open(_ saved: Saved, browse: (@MainActor (URL) -> Void)?) async throws -> [KnownTool] {
        await close()
        let keychain = keychain, link = saved.link
        let tokens = CraftTokens(saved.tokens) { tokens in
            // A token is renewed now and then, and only the latest one works.
            Task { @MainActor in try? keychain.save(String(decoding: JSONEncoder().encode(Saved(link: link, tokens: tokens)), as: UTF8.self)) }
        }
        let door = try await SignInDoor()
        defer { door.close() }
        var sign = OAuthConfiguration.authorizationCode(authentication: .dynamicRegistration, redirectURI: door.address, delegate: SignIn(door: door, browse: browse))
        sign.clientName = "Juneth Flashcard"
        let transport = HTTPClientTransport(
            endpoint: link, configuration: configuration, opensStandaloneStream: false, authorizer: OAuthAuthorizer(configuration: sign, tokenStorage: tokens)
        )
        let client = Client(name: "Juneth Flashcard", version: "1.0")
        _ = try await client.connect(transport: transport)
        self.client = client
        var tools: [Tool] = [], cursor: String?
        repeat {
            let page = try await client.listTools(cursor: cursor)
            tools += page.tools
            cursor = page.nextCursor
        } while cursor != nil && tools.count < 200
        // Saved even without any tokens, for a link that needs no sign-in.
        try keychain.save(String(decoding: JSONEncoder().encode(Saved(link: link, tokens: tokens.all)), as: UTF8.self))
        return tools.filter(Self.onlyReads).map {
            KnownTool(name: $0.name.hasPrefix("craft_") ? $0.name : "craft_\($0.name)", original: $0.name, description: $0.description ?? "", schema: $0.inputSchema)
        }
    }

    /// What the server says about a tool counts. If it says nothing, its name has to.
    static func onlyReads(_ tool: Tool) -> Bool {
        if let isReading = tool.annotations.readOnlyHint { return isReading }
        let words = Set(tool.name.lowercased().components(separatedBy: CharacterSet.letters.inverted))
        let writing: Set = ["write", "create", "update", "delete", "add", "append", "edit", "insert", "move", "remove", "set", "rename", "replace"]
        return words.isDisjoint(with: writing) && !words.isDisjoint(with: ["read", "search", "get", "list", "fetch", "find", "query"])
    }

    // MARK: Reading

    private var known: [KnownTool] {
        settings.data(forKey: Self.toolsKey).flatMap { try? JSONDecoder().decode([KnownTool].self, from: $0) } ?? []
    }

    /// As they're described to Gemini. None while it isn't connected.
    var tools: [Value] {
        guard state == .connected else { return [] }
        return known.map {
            ["type": "function", "name": .string($0.name), "description": .string("From the learner's notes in Craft. \($0.description)"), "parameters": $0.schema]
        }
    }

    func has(_ tool: String) -> Bool { state == .connected && known.contains { $0.name == tool } }

    func run(_ call: ToolCall) async -> TutorTools.Result {
        guard let tool = known.first(where: { $0.name == call.tool }) else { return .init(text: "There's no tool called \(call.tool).", isError: true) }
        do {
            if client == nil {
                guard let text = try await keychain.readForUse(), let saved = try? JSONDecoder().decode(Saved.self, from: Data(text.utf8)) else {
                    throw ToolError("The learner has to connect it again in the settings.")
                }
                _ = try await open(saved, browse: nil)
            }
            guard let client else { throw ToolError("It isn't connected.") }
            let reply = try await client.callTool(name: tool.original, arguments: call.arguments)
            let text = reply.content.compactMap { if case .text(let text, _, _) = $0 { text } else { nil } }.joined(separator: "\n")
            let cut = text.count > Self.longest ? text.prefix(Self.longest) + "\n(The rest was left out, as it's too long. Read it in parts.)" : text
            return .init(text: cut, isError: reply.isError ?? false)
        } catch {
            await close()
            return .init(text: "Craft couldn't be read. \(Self.reason(error))", isError: true)
        }
    }

    private static func reason(_ error: any Error) -> String {
        if let error = error as? ToolError { return error.message }
        if (error as? URLError)?.code == .notConnectedToInternet { return "There's no internet connection." }
        return "\(error)".localizedCaseInsensitiveContains("sign in") ? "The learner has to sign in again, in the settings." : error.localizedDescription
    }
}

/// What signing in gave, for each address it's for.
private nonisolated final class CraftTokens: OAuthTokenStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [URL: OAuthAccessToken]
    private let changed: @Sendable ([URL: OAuthAccessToken]) -> Void

    init(_ tokens: [URL: OAuthAccessToken], changed: @escaping @Sendable ([URL: OAuthAccessToken]) -> Void) { (self.tokens, self.changed) = (tokens, changed) }

    var all: [URL: OAuthAccessToken] { lock.withLock { tokens } }
    func load(for resource: URL) async throws -> OAuthAccessToken? { lock.withLock { tokens[resource] } }
    func save(_ token: OAuthAccessToken, for resource: URL) async throws { changed(lock.withLock { tokens[resource] = token; return tokens }) }
    func clear(for resource: URL) async throws { changed(lock.withLock { tokens[resource] = nil; return tokens }) }
}

private nonisolated struct SignIn: OAuthAuthorizationDelegate {
    let door: SignInDoor
    let browse: (@MainActor @Sendable (URL) -> Void)?

    func presentAuthorizationURL(_ url: URL, redirectURI: URL) async throws -> URL {
        guard let browse else { throw ToolError("Craft wants the learner to sign in again, in the settings.") }
        guard url.scheme == "https" else { throw ToolError("Its sign-in page isn't secure.") }
        await browse(url)
        return try await door.visitor()
    }
}

/// Where the browser comes back to after signing in: a page on this Mac that only this Mac can reach, for as long as it
/// takes.
nonisolated final class SignInDoor: @unchecked Sendable {
    let address: URL
    private let listener: NWListener
    private let visits: AsyncStream<URL>
    private let knock: AsyncStream<URL>.Continuation
    private static let queue = DispatchQueue(label: "me.abdul.tajnim.JunethFlashcard.sign-in")
    /// How long the learner has.
    private static let patience = Duration.seconds(300)

    init() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        let (visits, knock) = AsyncStream.makeStream(of: URL.self)
        (self.listener, self.visits, self.knock) = (listener, visits, knock)
        listener.newConnectionHandler = { Self.greet($0, knock) }
        let port: UInt16 = try await withCheckedThrowingContinuation { done in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    done.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error), .waiting(let error):
                    listener.stateUpdateHandler = nil
                    done.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: Self.queue)
        }
        address = URL(string: "http://127.0.0.1:\(port)/callback")!
    }

    func close() {
        listener.cancel()
        knock.finish()
    }

    /// Waits for the browser to come back.
    func visitor() async throws -> URL {
        let visits = visits, address = address
        return try await withThrowingTaskGroup(of: URL.self) { group in
            group.addTask {
                for await path in visits { return URL(string: path.absoluteString, relativeTo: address)?.absoluteURL ?? path }
                throw CancellationError()
            }
            group.addTask {
                try await Task.sleep(for: Self.patience)
                throw ToolError("Nobody signed in.")
            }
            defer { group.cancelAll() }
            guard let url = try await group.next() else { throw CancellationError() }
            return url
        }
    }

    private static func greet(_ visitor: NWConnection, _ knock: AsyncStream<URL>.Continuation) {
        visitor.start(queue: queue)
        visitor.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
            let line = data.map { String(decoding: $0, as: UTF8.self) }?.split(separator: "\r\n").first ?? ""
            let words = line.split(separator: " ")
            let path = words.count > 1 && words[0] == "GET" && words[1].hasPrefix("/callback") ? URL(string: String(words[1])) : nil
            let page = "<!doctype html><meta charset=utf-8><title>Juneth Flashcard</title><body style='font:17px -apple-system;text-align:center;padding-top:20vh'>"
                + (path == nil ? "There's nothing here." : "You can close this page and go back to Juneth Flashcard.")
            let reply = "HTTP/1.1 \(path == nil ? "404 Not Found" : "200 OK")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\nConnection: close\r\n\r\n\(page)"
            visitor.send(content: Data(reply.utf8), completion: .contentProcessed { _ in
                visitor.cancel()
                if let path { knock.yield(path) }
            })
        }
    }
}
