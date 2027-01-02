import Foundation
import Observation
import OSLog

/// Keeps each chat with the tutor in a file of its own beside the library, which is written whole on every save.
@Observable
final class ChatStore {
    /// `nil` keeps everything in memory.
    @ObservationIgnored private let folder: URL?
    /// `nil` until they're needed.
    private var chats: [TutorChat.ID: TutorChat]?
    @ObservationIgnored private let logger = Logger(subsystem: "me.abdul.tajnim.JunethFlashcard", category: "Chats")

    init(folder: URL?) { self.folder = folder }

    private func file(for id: TutorChat.ID) -> URL? { folder?.appending(path: "\(id.uuidString).json") }

    private func load() -> [TutorChat.ID: TutorChat] {
        if let chats { return chats }
        let files = folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        let found = files.filter { $0.pathExtension == "json" }.compactMap { file in
            (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(TutorChat.self, from: $0) }
        }
        let loaded = Dictionary(found.map { ($0.id, $0) }) { $1 }
        chats = loaded
        return loaded
    }

    /// Latest first.
    var all: [TutorChat] { load().values.sorted { $0.lastOn > $1.lastOn } }

    subscript(id: TutorChat.ID) -> TutorChat? { load()[id] }

    func latest(where matches: (TutorChat) -> Bool) -> TutorChat? { load().values.filter(matches).max { $0.lastOn < $1.lastOn } }

    func save(_ chat: TutorChat) {
        _ = load()
        chats?[chat.id] = chat
        guard let folder, let file = file(for: chat.id) else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(chat).write(to: file, options: .atomic)
        } catch {
            logger.error("Could not save a chat: \(error.localizedDescription)")
        }
    }

    func delete(_ id: TutorChat.ID) {
        _ = load()
        chats?[id] = nil
        if let file = file(for: id) { try? FileManager.default.removeItem(at: file) }
    }

    /// Lets go of what only Gemini needed, in chats that won't be carried on with.
    func trim(where isOver: (TutorChat) -> Bool) {
        for chat in all where !chat.steps.isEmpty && isOver(chat) {
            var chat = chat
            chat.steps = []
            for index in chat.messages.indices { chat.messages[index].start = nil }
            save(chat)
        }
    }

    /// For cards that are gone for good.
    func forget(cards ids: some Sequence<Card.ID>) {
        let ids = Set(ids)
        for chat in all where chat.home.card.map(ids.contains) ?? false { delete(chat.id) }
    }

    /// Puts the chats from a backup in place of all of these. One from before there were any leaves them.
    func replaceAll(with copy: URL) throws {
        guard let folder, FileManager.default.fileExists(atPath: copy.path) else { return }
        try FileManager.default.replaceFolder(folder, with: copy)
        chats = nil
    }
}

nonisolated extension FileManager {
    /// Puts a copy of one folder in place of another, which stays as it was if that doesn't work.
    func replaceFolder(_ folder: URL, with copy: URL) throws {
        let incoming = folder.deletingLastPathComponent().appending(path: "\(folder.lastPathComponent)-incoming")
        try? removeItem(at: incoming)
        if fileExists(atPath: copy.path) {
            try copyItem(at: copy, to: incoming)
        } else {
            try createDirectory(at: incoming, withIntermediateDirectories: true)
        }
        if fileExists(atPath: folder.path) {
            _ = try replaceItemAt(folder, withItemAt: incoming)
        } else {
            try moveItem(at: incoming, to: folder)
        }
    }
}
