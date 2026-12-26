import Foundation
import MCP
import OSLog
import Security

/// What the connector asks the app to do.
nonisolated struct ToolCall: Codable, Sendable {
    var tool: String
    var arguments: [String: Value] = [:]
}

nonisolated struct ToolReply: Codable, Hashable, Sendable {
    var text: String
    var isError = false
}

/// Carries calls from the connector to the app, over a socket in the sandbox container they share. Only this
/// program can get to it there, so neither side needs access to the network.
nonisolated enum LibraryLink {
    enum Failure: LocalizedError {
        case appIsClosed, noReply

        var errorDescription: String? {
            switch self {
            case .appIsClosed: "Juneth Flashcard is closed."
            case .noReply: "Juneth Flashcard closed before it answered. Read the deck or card to see whether the change was made."
            }
        }
    }

    private struct Message: Codable { var key: String; var call: ToolCall }

    private static let logger = Logger(subsystem: "me.abdul.tajnim.JunethFlashcard", category: "Connector")
    /// Short, as a socket's path can't be longer than 103 bytes.
    private static var socketPath: String { NSHomeDirectory() + "/mcp.sock" }
    private static var keyPath: String { NSHomeDirectory() + "/mcp.key" }

    // MARK: In the app

    /// Answers calls for as long as the app is open. They're run one at a time, on the main actor.
    static func listen(answer: @escaping @MainActor @Sendable (ToolCall) -> ToolReply) {
        do {
            let key = try makeKey()
            unlink(socketPath)
            let listener = try open { bind($0, $1, $2) }
            guard chmod(socketPath, 0o600) == 0, Darwin.listen(listener, 8) == 0 else { throw POSIXError(.EIO) }
            Thread.detachNewThread {
                while true {
                    let caller = accept(listener, nil, nil)
                    guard caller >= 0 else {
                        if errno == EINTR || errno == ECONNABORTED { continue }
                        return
                    }
                    Task.detached { await respond(to: caller, key: key, answer: answer) }
                }
            }
        } catch {
            logger.error("Claude can't reach the library: \(error.localizedDescription)")
        }
    }

    private static func respond(to caller: Int32, key: String, answer: @MainActor @Sendable (ToolCall) -> ToolReply) async {
        let handle = FileHandle(fileDescriptor: caller, closeOnDealloc: true)
        quietly(caller)
        guard let data = try? handle.readToEnd(),
              let message = try? JSONDecoder().decode(Message.self, from: data), message.key == key else { return }
        let reply = await answer(message.call)
        if let data = try? JSONEncoder().encode(reply) { try? handle.write(contentsOf: data) }
    }

    /// A new one each time the app opens.
    private static func makeKey() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw POSIXError(.EIO) }
        let key = Data(bytes).base64EncodedString()
        unlink(keyPath)
        guard FileManager.default.createFile(atPath: keyPath, contents: Data(key.utf8), attributes: [.posixPermissions: 0o600]) else {
            throw POSIXError(.EIO)
        }
        return key
    }

    // MARK: In the connector

    static func send(_ call: ToolCall) throws -> ToolReply {
        guard let socket = try? open({ connect($0, $1, $2) }),
              let key = try? String(contentsOfFile: keyPath, encoding: .utf8) else { throw Failure.appIsClosed }
        let handle = FileHandle(fileDescriptor: socket, closeOnDealloc: true)
        try handle.write(contentsOf: JSONEncoder().encode(Message(key: key, call: call)))
        shutdown(socket, SHUT_WR)
        guard let data = try handle.readToEnd(), let reply = try? JSONDecoder().decode(ToolReply.self, from: data) else {
            throw Failure.noReply
        }
        return reply
    }

    // MARK: Sockets

    private static func open(_ attach: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32) throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(socketPath.utf8)
        guard path.count < MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }

        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard socket >= 0 else { throw POSIXError(.EIO) }
        quietly(socket)
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { attach(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard result == 0 else {
            let code = POSIXErrorCode(rawValue: errno) ?? .EIO
            close(socket)
            throw POSIXError(code)
        }
        return socket
    }

    /// Writing to a side that has gone gives an error instead of ending the program.
    private static func quietly(_ socket: Int32) {
        var on: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }
}
