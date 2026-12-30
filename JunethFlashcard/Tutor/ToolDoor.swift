import Foundation
import MCP
import Network

/// Where Claude Code finds the tutor's tools: an MCP server that only this Mac can reach, for as long as one answer
/// takes. It opens to whoever has the ticket, which is made anew each time.
nonisolated final class ToolDoor: Sendable {
    let port: UInt16
    let ticket: String
    private let listener: NWListener
    private static let queue = DispatchQueue(label: "me.abdul.tajnim.JunethFlashcard.tools")
    /// Far more than a hundred cards take.
    private static let longest = 20_000_000

    private struct Offer: Sendable {
        let ticket: String
        let tools: [Value]
        let run: @Sendable (ToolCall) async -> ToolReply
    }

    /// - Parameter tools: As they're described to Gemini.
    init(tools: [Value], run: @escaping @Sendable (ToolCall) async -> ToolReply) async throws {
        ticket = UUID().uuidString
        let offer = Offer(ticket: ticket, tools: tools.compactMap(Self.described), run: run)
        (listener, port) = try await NWListener.onThisMac(queue: Self.queue) { visitor in
            visitor.start(queue: Self.queue)
            Self.read(from: visitor, Data(), offer)
        }
    }

    func close() { listener.cancel() }

    private static func described(_ tool: Value) -> Value? {
        guard let fields = tool.objectValue, let name = fields["name"] else { return nil }
        return ["name": name, "description": fields["description"] ?? "", "inputSchema": fields["parameters"] ?? ["type": "object"]]
    }

    // MARK: HTTP

    private static func read(from visitor: NWConnection, _ before: Data, _ offer: Offer) {
        visitor.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isOver, error in
            let all = before + (data ?? Data())
            guard let request = Request(all) else {
                if isOver || error != nil || all.count > longest { visitor.cancel() } else { read(from: visitor, all, offer) }
                return
            }
            Task {
                let (status, body) = await answer(request, offer)
                let head = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                visitor.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in visitor.cancel() })
            }
        }
    }

    /// `nil` until all of it is there.
    private struct Request {
        let method: String
        let ticket: String?
        let body: Data

        init?(_ data: Data) {
            guard let end = data.firstRange(of: Data("\r\n\r\n".utf8)) else { return nil }
            let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            let length = headers["content-length"].flatMap(Int.init) ?? 0
            guard length >= 0, data.distance(from: end.upperBound, to: data.endIndex) >= length else { return nil }
            method = lines[0].split(separator: " ").first.map(String.init) ?? ""
            ticket = headers["authorization"].flatMap { $0.hasPrefix("Bearer ") ? String($0.dropFirst(7)) : nil }
            body = data[end.upperBound...].prefix(length)
        }
    }

    // MARK: MCP

    private static func answer(_ request: Request, _ offer: Offer) async -> (status: String, body: Data) {
        guard request.ticket == offer.ticket else { return ("403 Forbidden", Data()) }
        guard request.method == "POST" else { return ("405 Method Not Allowed", Data()) }
        guard let message = (try? JSONDecoder().decode(Value.self, from: request.body))?.objectValue else { return ("400 Bad Request", Data()) }
        // It only tells something, and wants no answer.
        guard let id = message["id"], let method = message["method"]?.stringValue else { return ("202 Accepted", Data()) }
        var reply: [String: Value] = ["jsonrpc": "2.0", "id": id]
        let input = message["params"]?.objectValue ?? [:]
        switch method {
        case "initialize":
            reply["result"] = [
                "protocolVersion": input["protocolVersion"] ?? "2025-06-18", "capabilities": ["tools": [:]], "serverInfo": ["name": "juneth", "version": "1.0.0"]
            ]
        case "ping": reply["result"] = [:]
        case "tools/list": reply["result"] = ["tools": .array(offer.tools)]
        case "tools/call":
            let result = await offer.run(ToolCall(tool: input["name"]?.stringValue ?? "", arguments: input["arguments"]?.objectValue ?? [:]))
            reply["result"] = ["content": [["type": "text", "text": .string(result.text)]], "isError": .bool(result.isError)]
        default: reply["error"] = ["code": -32601, "message": "There's no such method."]
        }
        return ("200 OK", (try? JSONEncoder().encode(Value.object(reply))) ?? Data())
    }
}

nonisolated extension NWListener {
    /// Listens on a free port that only this Mac can reach.
    static func onThisMac(queue: DispatchQueue, greet: @escaping @Sendable (NWConnection) -> Void) async throws -> (NWListener, UInt16) {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = greet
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
            listener.start(queue: queue)
        }
        return (listener, port)
    }
}
