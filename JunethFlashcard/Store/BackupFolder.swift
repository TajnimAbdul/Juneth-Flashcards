import Foundation
import Observation
import OSLog

/// A folder outside the app that the learner chose, such as one in iCloud Drive. Backups are copied there too, so they
/// outlive this Mac.
@Observable
final class BackupFolder {
    /// What it's called. `nil` until one is chosen.
    private(set) var name: String?
    private(set) var copiedOn: Date?
    /// True if the last copy didn't work, or the folder couldn't be reached.
    private(set) var hasProblem = false

    @ObservationIgnored private let settings: UserDefaults
    @ObservationIgnored private let logger = Logger(subsystem: "me.abdul.tajnim.JunethFlashcard", category: "Backups")

    private enum Key {
        static let bookmark = "backupFolder", name = "backupFolderName", copiedOn = "backupFolderCopiedOn", mac = "backupMacID"
    }

    enum Failure: Error { case isUnreachable }

    init(settings: UserDefaults) {
        self.settings = settings
        name = settings.string(forKey: Key.name)
        copiedOn = settings.object(forKey: Key.copiedOn) as? Date
    }

    var isChosen: Bool { name != nil }

    /// Remembers a folder from the system's own panel, which is what lets the app into it.
    func choose(_ url: URL) throws {
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        settings.set(try url.bookmarkData(options: .withSecurityScope), forKey: Key.bookmark)
        name = FileManager.default.displayName(atPath: url.path)
        settings.set(name, forKey: Key.name)
        setCopied(nil)
        hasProblem = false
    }

    /// Stops copying. What's in the folder stays there.
    func forget() {
        for key in [Key.bookmark, Key.name, Key.copiedOn] { settings.removeObject(forKey: key) }
        (name, copiedOn, hasProblem) = (nil, nil, false)
    }

    private func setCopied(_ date: Date?) {
        copiedOn = date
        settings.set(date, forKey: Key.copiedOn)
    }

    /// Tells this copy of the app from those on other Macs. Two can have the same name.
    private var macID: String {
        if let id = settings.string(forKey: Key.mac) { return id }
        let id = String(UUID().uuidString.prefix(8))
        settings.set(id, forKey: Key.mac)
        return id
    }

    // MARK: Getting in

    /// One at a time and off the main thread, as a folder can be on a slow disk or still in the cloud.
    private nonisolated static let queue = DispatchQueue(label: "me.abdul.tajnim.JunethFlashcard.backups", qos: .utility)
    /// How long quitting waits for the last copy.
    private static let patience = 5.0

    private nonisolated struct Visit: Sendable {
        let bookmark: Data?
        let macID: String

        /// Follows the folder if it's been moved, but not to the Trash.
        func run<Result>(_ work: (BackupCopies) throws -> Result) throws -> Result {
            guard let bookmark else { throw Failure.isUnreachable }
            var isStale = false
            let url = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale)
            guard url.startAccessingSecurityScopedResource() else { throw Failure.isUnreachable }
            defer { url.stopAccessingSecurityScopedResource() }
            guard !url.pathComponents.contains(".Trash"), (try? url.checkResourceIsReachable()) == true else { throw Failure.isUnreachable }
            return try work(BackupCopies(chosen: url, macID: macID))
        }
    }

    private var visit: Visit { Visit(bookmark: settings.data(forKey: Key.bookmark), macID: macID) }

    /// Copies a backup into the folder, then deletes the original along with the folder it's in.
    ///
    /// - Parameter pictures: The folder with the images on the cards.
    func copy(_ backup: Backup, pictures: URL?, calendar: Calendar) async {
        let visit = visit
        let result = await withCheckedContinuation { done in
            Self.queue.async { done.resume(returning: Self.copy(backup, pictures, visit, calendar)) }
        }
        finish(result, visit)
    }

    /// The same, but doesn't come back until it's done, for when the app is about to quit. Gives up on a folder that
    /// doesn't answer, and returns false.
    func copyNow(_ backup: Backup, pictures: URL?, calendar: Calendar) -> Bool {
        let visit = visit, done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: Result<Date, Error>?
        Self.queue.async(qos: .userInitiated) {
            result = Self.copy(backup, pictures, visit, calendar)
            done.signal()
        }
        guard done.wait(timeout: .now() + Self.patience) == .success, let result else { return false }
        finish(result, visit)
        return true
    }

    private nonisolated static func copy(_ backup: Backup, _ pictures: URL?, _ visit: Visit, _ calendar: Calendar) -> Result<Date, Error> {
        defer { try? FileManager.default.removeItem(at: backup.folder.deletingLastPathComponent()) }
        return Result { try visit.run { try $0.add(backup, pictures: pictures, calendar: calendar) } }.map { backup.date }
    }

    private func finish(_ result: Result<Date, Error>, _ visit: Visit) {
        // Another folder may have been chosen in the meantime.
        guard visit.bookmark == settings.data(forKey: Key.bookmark), isChosen else { return }
        switch result {
        case .success(let date):
            setCopied(date)
            hasProblem = false
        case .failure(let error):
            hasProblem = true
            logger.error("Could not copy a backup: \(error.localizedDescription)")
        }
    }

    /// The backups that other Macs put there, and how many of them couldn't be read, as when they're still in the
    /// cloud and there's no connection.
    func fromOtherMacs() async -> (backups: [BackupSummary], unreadable: Int) {
        guard isChosen else { return ([], 0) }
        let visit = visit
        let result = await withCheckedContinuation { done in
            Self.queue.async(qos: .userInitiated) {
                done.resume(returning: Result {
                    try visit.run { copies in
                        let found = copies.fromOtherMacs
                        let read = found.compactMap { BackupSummary($0.backup, from: $0.mac) }
                        return (read, found.count - read.count)
                    }
                })
            }
        }
        switch result {
        case .success(let found):
            return found
        case .failure(let error):
            if visit.bookmark == settings.data(forKey: Key.bookmark), isChosen { hasProblem = true }
            logger.error("Could not look for backups: \(error.localizedDescription)")
            return ([], 0)
        }
    }

    /// Brings a backup over from the folder, whole, before anything is done with it.
    func fetch(_ backup: Backup) async throws -> Backup {
        let visit = visit
        return try await withCheckedThrowingContinuation { done in
            Self.queue.async(qos: .userInitiated) { done.resume(with: Result { try visit.run { _ in try backup.fetched() } }) }
        }
    }
}

/// What the app keeps in the folder: a folder of its own, with one inside for each Mac. A Mac only ever changes its own,
/// so the sample decks on a new one can't push out the backups from the old one.
nonisolated struct BackupCopies {
    static let folderName = "Juneth Flashcard Backups"

    let root: URL
    let macID: String
    var macName = Self.thisMac

    /// On a new Mac, the learner may well choose the app's own folder, not the one it's in.
    init(chosen: URL, macID: String) {
        root = chosen.lastPathComponent == Self.folderName ? chosen : chosen.appending(path: Self.folderName)
        self.macID = macID
    }

    private static var thisMac: String {
        let name = (Host.current().localizedName ?? "").components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
        return name.isEmpty || name.hasPrefix(".") ? "Mac" : name
    }

    private var files: FileManager { .default }

    private func folders(in folder: URL) -> [URL] { (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] }

    /// Goes by the ID, as the Mac may have been renamed.
    private func isOwn(_ folder: URL) -> Bool { folder.lastPathComponent.hasSuffix(" \(macID)") }

    private var own: URL { folders(in: root).first(where: isOwn) ?? root.appending(path: "\(macName) \(macID)") }

    /// Keeps the latest backup of each day, and lets go of old ones as on this Mac. Each image is only copied once, and
    /// stays: finding out whether an old backup still needs it could mean downloading them all.
    func add(_ backup: Backup, pictures: URL?, calendar: Calendar) throws {
        let own = own
        try files.createDirectory(at: own, withIntermediateDirectories: true)
        // Gets its name once it's whole, so one that was cut short is never taken for a backup.
        let unfinished = own.appending(path: "unfinished")
        try? files.removeItem(at: unfinished)
        try files.copyItem(at: backup.folder, to: unfinished)
        let copy = own.appending(path: backup.folder.lastPathComponent)
        // First, so a backup is never there without them.
        if let pictures { try PictureStore.copyMissing(from: pictures, to: Backup(in: own, date: backup.date).pictures) }
        if files.fileExists(atPath: copy.path) { try files.removeItem(at: copy) }
        try files.moveItem(at: unfinished, to: copy)

        let all = BackupStore.backups(in: own), day = calendar.studyDay(for: backup.date)
        let earlier = all.filter { $0.folder.lastPathComponent != copy.lastPathComponent && calendar.studyDay(for: $0.date) == day }
        for old in earlier + BackupStore.outdated(all, at: backup.date, calendar: calendar) { try? files.removeItem(at: old.folder) }
    }

    /// With the name of the Mac each came from.
    var fromOtherMacs: [(mac: String, backup: Backup)] {
        folders(in: root).filter { !isOwn($0) }.flatMap { folder in
            let mac = folder.lastPathComponent.replacing(/\ [0-9A-F]{8}$/, with: "")
            return BackupStore.backups(in: folder).map { (mac, $0) }
        }
    }
}
