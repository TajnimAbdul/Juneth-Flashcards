import Foundation
import OSLog

/// Keeps each card's history in a file of its own beside the library, which is written whole on every save.
final class HistoryStore {
    /// `nil` keeps everything in memory.
    private let folder: URL?
    private var histories: [Card.ID: CardHistory] = [:]
    private let logger = Logger(subsystem: "me.abdul.tajnim.JunethFlashcard", category: "History")

    init(folder: URL?) { self.folder = folder }

    private func file(for id: Card.ID) -> URL? { folder?.appending(path: "\(id.uuidString).json") }

    subscript(id: Card.ID) -> CardHistory? {
        if let history = histories[id] { return history }
        guard let file = file(for: id), let data = try? Data(contentsOf: file) else { return nil }
        guard let history = try? JSONDecoder().decode(CardHistory.self, from: data), history.isIntact else {
            // Kept under another name, as a library that can't be read is.
            let copy = file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: copy)
            return nil
        }
        histories[id] = history
        return history
    }

    func save(_ history: CardHistory, for id: Card.ID) {
        histories[id] = history
        guard let folder, let file = file(for: id) else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(history).write(to: file, options: .atomic)
        } catch {
            logger.error("Could not save a card's history: \(error.localizedDescription)")
        }
    }

    /// Puts the histories from a backup in place of all of these. An old backup may have none.
    func replaceAll(with copy: URL) throws {
        guard let folder else { return }
        let files = FileManager.default
        let incoming = folder.deletingLastPathComponent().appending(path: "history-incoming")
        try? files.removeItem(at: incoming)
        if files.fileExists(atPath: copy.path) {
            try files.copyItem(at: copy, to: incoming)
        } else {
            try files.createDirectory(at: incoming, withIntermediateDirectories: true)
        }
        if files.fileExists(atPath: folder.path) {
            _ = try files.replaceItemAt(folder, withItemAt: incoming)
        } else {
            try files.moveItem(at: incoming, to: folder)
        }
        histories = [:]
    }

    /// For cards that are gone for good.
    func forget(_ ids: some Sequence<Card.ID>) {
        for id in ids {
            histories[id] = nil
            if let file = file(for: id) { try? FileManager.default.removeItem(at: file) }
        }
    }
}
