import Foundation

/// A copy of the library, its cards' histories, the chats with the tutor and the learner's settings, as they were at one
/// moment. It only names the
/// images on the cards. On this Mac, they stay with the library for as long as a backup does.
nonisolated struct Backup: Identifiable, Hashable, Sendable {
    let folder: URL
    let date: Date
    /// Made just before an older backup was restored, so that can be undone. The others are made once a day.
    let isBeforeRestoring: Bool
    /// The date of the backup that was restored then. The first ones made before restoring don't say.
    let restored: Date?

    var id: URL { folder }
    var library: URL { folder.appending(path: "library.json") }
    var history: URL { folder.appending(path: "history") }
    /// Missing in backups from before there were any.
    var chats: URL { folder.appending(path: "chats") }
    /// In the learner's own folder, and in one fetched from there, the images are beside the backups that share them.
    var pictures: URL { folder.deletingLastPathComponent().appending(path: "images") }
    private var settingsFile: URL { folder.appending(path: "settings.json") }

    private static let restoringSuffix = " before restoring"
    /// In UTC, so the order holds in any time zone. A colon isn't allowed in a file's name.
    private static let format = Date.ISO8601FormatStyle(timeSeparator: .omitted)

    init(in parent: URL, date: Date, isBeforeRestoring: Bool = false, restored: Date? = nil) {
        self.date = date
        self.isBeforeRestoring = isBeforeRestoring || restored != nil
        self.restored = restored
        let suffix = self.isBeforeRestoring ? Self.restoringSuffix + (restored.map { " " + $0.formatted(Self.format) } ?? "") : ""
        folder = parent.appending(path: date.formatted(Self.format) + suffix)
    }

    /// `nil` for a folder that isn't a backup, or is one that wasn't finished.
    init?(folder: URL) {
        let parts = folder.lastPathComponent.components(separatedBy: Self.restoringSuffix)
        guard let date = try? Date(parts[0], strategy: Self.format) else { return nil }
        isBeforeRestoring = parts.count > 1
        restored = parts.count > 1 ? try? Date(parts[1].trimmingCharacters(in: .whitespaces), strategy: Self.format) : nil
        self.folder = folder
        self.date = date
    }

    func read() throws -> Library { try JSONDecoder().decode(Library.self, from: Data(contentsOf: library)) }

    /// `nil` in backups from before settings were kept.
    var settings: BackedUpSettings? {
        (try? Data(contentsOf: settingsFile)).flatMap { try? JSONDecoder().decode(BackedUpSettings.self, from: $0) }
    }

    /// Copies it to a temporary folder. It's read file by file, which waits for any that are still in the cloud.
    func fetched() throws -> Backup {
        let files = FileManager.default
        let copy = Backup(in: files.temporaryDirectory.appending(path: UUID().uuidString), date: date, isBeforeRestoring: isBeforeRestoring, restored: restored)
        try files.createDirectory(at: copy.history, withIntermediateDirectories: true)
        try Data(contentsOf: library).write(to: copy.library)
        if files.fileExists(atPath: settingsFile.path) { try Data(contentsOf: settingsFile).write(to: copy.settingsFile) }
        for (folder, copy) in [(history, copy.history), (chats, copy.chats)] where files.fileExists(atPath: folder.path) {
            try files.createDirectory(at: copy, withIntermediateDirectories: true)
            for file in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                try Data(contentsOf: file).write(to: copy.appending(path: file.lastPathComponent))
            }
        }
        try fetchPictures(for: copy)
        return copy
    }
}

private nonisolated extension Backup {
    /// Only those that the copy names. One that's missing doesn't keep the rest from being restored.
    func fetchPictures(for copy: Backup) throws {
        let files = FileManager.default
        let others = [copy.history, copy.chats].flatMap { (try? files.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
        let named = try ([copy.library] + others).reduce(into: Set<String>()) { try $0.formUnion(Picture.files(namedIn: Data(contentsOf: $1))) }
        let present = named.filter { files.fileExists(atPath: pictures.appending(path: $0).path) }
        guard !present.isEmpty else { return }
        try files.createDirectory(at: copy.pictures, withIntermediateDirectories: true)
        for name in present { try Data(contentsOf: pictures.appending(path: name)).write(to: copy.pictures.appending(path: name)) }
    }
}

/// The settings that aren't in the library but should come along to a new Mac. Light or dark mode isn't one: restoring
/// leaves it as it is.
nonisolated struct BackedUpSettings: Codable, Hashable, Sendable {
    var savedColors: String?
    /// Empty for the standard one. `nil` in backups from before there was one, which leave it as it is.
    var tutorPrompt: String?
    /// Empty and zero for the standard model and no limit.
    var tutorModel: String?
    var tutorLimit: Double?
    /// `nil` if it was never turned on or off. On a Mac where Claude isn't set up, it does nothing.
    var tutorClaude: Bool?
    /// What's shown for answers that go by a plan. Empty for the standard.
    var tutorPlanUsage: String?

    init(from defaults: UserDefaults) {
        savedColors = defaults.string(forKey: SavedColors.storageKey)
        tutorPrompt = defaults.string(forKey: TutorPrompt.storageKey) ?? ""
        tutorModel = defaults.string(forKey: TutorModel.storageKey) ?? ""
        tutorLimit = defaults.double(forKey: TutorSpending.limitKey)
        tutorClaude = defaults.object(forKey: Tutor.claudeKey) as? Bool
        tutorPlanUsage = defaults.string(forKey: PlanUsage.storageKey) ?? ""
    }

    func apply(to defaults: UserDefaults) {
        if let savedColors {
            defaults.set(savedColors, forKey: SavedColors.storageKey)
        } else {
            defaults.removeObject(forKey: SavedColors.storageKey)
        }
        for (key, value) in [(TutorPrompt.storageKey, tutorPrompt), (TutorModel.storageKey, tutorModel), (PlanUsage.storageKey, tutorPlanUsage)] {
            guard let value else { continue }
            if value.isEmpty { defaults.removeObject(forKey: key) } else { defaults.set(value, forKey: key) }
        }
        if let tutorLimit { defaults.set(tutorLimit, forKey: TutorSpending.limitKey) }
        if let tutorClaude { defaults.set(tutorClaude, forKey: Tutor.claudeKey) }
    }
}

/// A backup and how much is in it, for the list to choose from.
nonisolated struct BackupSummary: Identifiable, Hashable, Sendable {
    let backup: Backup
    let deckCount: Int
    let cardCount: Int
    /// The other Mac it was made on. `nil` for one from this Mac.
    let mac: String?

    var id: Backup.ID { backup.id }

    /// `nil` if it can't be read, and so can't be restored.
    init?(_ backup: Backup, from mac: String? = nil) {
        guard let library = try? backup.read() else { return nil }
        self.backup = backup
        self.mac = mac
        deckCount = library.decks.count
        cardCount = library.decks.map(\.cards.count).reduce(0, +)
    }
}

/// Keeps the backups in a folder beside the library. The files are copied as they are, which takes next to no room on
/// a Mac's disk: a copy shares its data with the original until one of them changes.
nonisolated struct BackupStore: Sendable {
    /// How many daily backups are kept before they're thinned out to one a week.
    static let dailyCount = 14
    /// How many days a weekly backup is kept: 13 weeks.
    static let weeklyDays = 91
    /// How many days one made before restoring is kept.
    static let restoringDays = 30

    let library: URL
    let history: URL

    private var folder: URL { library.deletingLastPathComponent().appending(path: "backups") }
    private var chats: URL { library.deletingLastPathComponent().appending(path: "chats") }
    private var files: FileManager { .default }

    /// Newest first.
    var all: [Backup] { Self.backups(in: folder) }

    static func backups(in folder: URL) -> [Backup] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap(Backup.init).sorted { $0.date > $1.date }
    }

    /// Goes beside the others unless it's given another `folder`. Pass `restored`, a backup's date, for one made just
    /// before that's restored.
    @discardableResult
    func make(at date: Date, settings: BackedUpSettings, restored: Date? = nil, in other: URL? = nil) throws -> Backup {
        let folder = other ?? folder
        var backup = Backup(in: folder, date: date, restored: restored)
        while files.fileExists(atPath: backup.folder.path) {
            backup = Backup(in: folder, date: backup.date.addingTimeInterval(1), restored: restored)
        }
        // Gets its name once it's whole, so one that was cut short is never taken for a backup.
        let unfinished = folder.appending(path: "unfinished")
        try? files.removeItem(at: unfinished)
        try files.createDirectory(at: unfinished, withIntermediateDirectories: true)
        try files.copyItem(at: library, to: unfinished.appending(path: library.lastPathComponent))
        if files.fileExists(atPath: history.path) {
            try files.copyItem(at: history, to: unfinished.appending(path: history.lastPathComponent))
        }
        // There even when it's empty, which says that there were none yet.
        let copy = unfinished.appending(path: chats.lastPathComponent)
        if files.fileExists(atPath: chats.path) {
            try files.copyItem(at: chats, to: copy)
        } else {
            try files.createDirectory(at: copy, withIntermediateDirectories: true)
        }
        try JSONEncoder().encode(settings).write(to: unfinished.appending(path: "settings.json"))
        try files.moveItem(at: unfinished, to: backup.folder)
        return backup
    }

    /// Makes today's backup if there isn't one yet, and lets go of old ones. Returns whether it made one.
    @discardableResult
    func makeDaily(at date: Date, settings: BackedUpSettings, calendar: Calendar) throws -> Bool {
        let today = calendar.studyDay(for: date)
        guard files.fileExists(atPath: library.path),
              !all.contains(where: { !$0.isBeforeRestoring && calendar.studyDay(for: $0.date) == today }) else { return false }
        try make(at: date, settings: settings)
        for backup in Self.outdated(all, at: date, calendar: calendar) { try? files.removeItem(at: backup.folder) }
        return true
    }

    /// The backups to let go of. The latest daily ones always stay, however long the app was closed. Of those before
    /// them, the first of each week does, so the choice is the same every day.
    static func outdated(_ backups: [Backup], at date: Date, calendar: Calendar) -> [Backup] {
        func age(_ backup: Backup) -> Int {
            calendar.dateComponents([.day], from: calendar.studyDay(for: backup.date), to: calendar.studyDay(for: date)).day ?? 0
        }
        func week(_ backup: Backup) -> Date? { calendar.dateInterval(of: .weekOfYear, for: calendar.studyDay(for: backup.date))?.start }

        let daily = backups.filter { !$0.isBeforeRestoring }.sorted { $0.date < $1.date }
        var weeks: Set<Date?> = []
        let firstOfWeek = Set(daily.filter { weeks.insert(week($0)).inserted })
        return daily.dropLast(dailyCount).filter { age($0) > weeklyDays || !firstOfWeek.contains($0) }
            + backups.filter { $0.isBeforeRestoring && age($0) > restoringDays }
    }
}
