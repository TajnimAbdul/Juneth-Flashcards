import AppKit
import Foundation
import SwiftUI
import Testing
@testable import JunethFlashcard

@MainActor
final class BackupTests {
    private final class Clock { var now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 14, hour: 10))! }

    private let clock = Clock()
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var url: URL { folder.appending(path: "library.json") }

    private let suite = UUID().uuidString
    private lazy var settings = UserDefaults(suiteName: suite)!

    deinit {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func open() -> LibraryStore {
        let clock = clock
        return LibraryStore(fileURL: url, settings: settings, now: { clock.now })
    }

    private func pass(days: Int = 0, hours: Int = 0) {
        clock.now = Calendar.current.date(byAdding: DateComponents(day: days, hour: hours), to: clock.now)!
    }

    private var backups: [Backup] { BackupStore(library: url, history: folder.appending(path: "history")).all }

    // MARK: Making them

    @Test func oneIsMadeEachDayBeforeAnythingChanges() throws {
        var store = open()
        // Nothing has been saved yet.
        #expect(backups.isEmpty)
        store.finishReview()

        pass(days: 1)
        store = open()
        let backup = try #require(backups.first)
        #expect(backups.count == 1 && backup.date == clock.now && !backup.isBeforeRestoring)
        #expect(try Data(contentsOf: backup.library) == Data(contentsOf: url))
        _ = store.createDeck("Later")
        #expect(try backup.read().decks.count == 5)

        // Once a day is enough.
        pass(hours: 3)
        _ = open()
        #expect(backups.count == 1)
        pass(days: 1)
        _ = open()
        #expect(backups.count == 2)
        #expect(try backups.first?.read().decks.count == 6)
    }

    @Test func oneIsMadeWhenTheDayChangesWhileTheAppIsOpen() {
        let store = open()
        store.finishReview()
        store.noticeNewDay()
        #expect(backups.isEmpty)
        // 3 am still belongs to the day before.
        pass(hours: 17)
        store.noticeNewDay()
        #expect(backups.isEmpty)
        pass(hours: 1)
        store.noticeNewDay()
        #expect(backups.count == 1)
    }

    @Test func aLibraryThatCannotBeReadIsNotBackedUp() async throws {
        open().finishReview()
        pass(days: 1)
        _ = open()
        try Data("not json".utf8).write(to: url)
        pass(days: 1)
        let store = open()
        #expect(backups.count == 1)
        // The good one is there to go back to.
        let summary = try #require(await store.backupSummaries().first)
        try store.restore(summary.backup)
        #expect(store.library == (try summary.backup.read()))
    }

    @Test func oneThatWasCutShortIsNotTakenForABackup() async throws {
        let store = open()
        store.finishReview()
        try FileManager.default.createDirectory(at: folder.appending(path: "backups/unfinished"), withIntermediateDirectories: true)
        #expect(backups.isEmpty)
        #expect(await store.backupSummaries().isEmpty)
        pass(days: 1)
        _ = open()
        #expect(backups.count == 1)
    }

    // MARK: Letting go of them

    private func made(daysAgo days: [Int], isBeforeRestoring: Bool = false) -> [Backup] {
        days.map { Backup(in: folder, date: Calendar.current.date(byAdding: .day, value: -$0, to: clock.now)!, isBeforeRestoring: isBeforeRestoring) }
    }

    /// Opens the app every day for half a year.
    @Test func keepsTwoWeeksOfDaysThenThreeMonthsOfWeeks() {
        var kept: [Backup] = []
        for _ in 0..<180 {
            pass(days: 1)
            kept += made(daysAgo: [0])
            let outdated = Set(BackupStore.outdated(kept, at: clock.now, calendar: .current))
            kept.removeAll(where: outdated.contains)
        }
        let ages = kept.map { Calendar.current.dateComponents([.day], from: $0.date, to: clock.now).day! }.sorted()
        #expect(Array(ages.prefix(14)) == Array(0..<14))
        let weekly = ages.dropFirst(14)
        #expect((11...12).contains(weekly.count) && weekly.last! <= 91 && weekly.last! > 84)
        #expect(zip(weekly, weekly.dropFirst()).allSatisfy { $1 - $0 == 7 })
    }

    @Test func theLatestStayHoweverLongTheAppWasClosed() {
        let old = made(daysAgo: Array(200..<220))
        let outdated = BackupStore.outdated(old + made(daysAgo: [0]), at: clock.now, calendar: .current)
        #expect(Set(outdated) == Set(old.suffix(7)))
    }

    @Test func thoseMadeBeforeRestoringStayForAMonth() {
        let backups = made(daysAgo: [0, 30, 31], isBeforeRestoring: true)
        #expect(BackupStore.outdated(backups, at: clock.now, calendar: .current) == [backups[2]])
    }

    /// The first ones didn't say which backup was restored.
    @Test func readsTheNamesOfOlderOnes() throws {
        let old = try #require(Backup(folder: folder.appending(path: "2026-12-26T123745Z before restoring")))
        #expect(old.isBeforeRestoring && old.restored == nil)
        let new = Backup(in: folder, date: old.date, restored: old.date.addingTimeInterval(-86_400))
        #expect(Backup(folder: new.folder) == new && new.isBeforeRestoring)
    }

    // MARK: Going back to one

    @Test func everythingGoesBackAndCanBeBroughtForwardAgain() async throws {
        var store = open()
        let card = store.decks[0].cards[0].id, binned = store.decks[1].cards[0].id
        store.write([Block(.title, "First")], on: .front, of: card)
        store.deleteCard(binned)
        let versions = store.versions(of: card)
        pass(days: 1)
        store = open()
        let before = store.library

        pass(hours: 1)
        store.write([Block(.title, "Second")], on: .front, of: card)
        store.recordReview(of: card, rating: .good, comesBack: false)
        store.setStyle(CardStyle(card: RGB(0xDEE8FC)), forDeck: store.decks[2].id)
        store.delete(store.decks[3].id)
        _ = store.createDeck("New")
        store.newCardLimit = .unlimited
        let after = store.library, laterVersions = store.versions(of: card)
        #expect(laterVersions.count == versions.count + 1)

        let daily = try #require(await store.backupSummaries().first)
        #expect(daily.deckCount == before.decks.count && daily.cardCount == before.decks.flatMap(\.cards).count)
        try store.restore(daily.backup)
        #expect(store.library.decks == before.decks && store.library.order == before.order && store.library.log == before.log)
        #expect(store.newCardLimit == before.newCardLimit && store.binnedItems.map(\.id) == before.bin.map(\.id))
        #expect(store.versions(of: card).map(\.id) == versions.map(\.id))
        // The rating it undid can't be taken back again.
        let schedule = store.card(card)?.schedule
        store.undoReview(of: card)
        #expect(store.card(card)?.schedule == schedule)
        // It lasts, and what comes after is saved as usual.
        #expect(open().library == store.library)

        let undo = try #require(backups.first)
        #expect(undo.isBeforeRestoring && backups.count == 2)
        #expect(undo.restored == daily.backup.date && daily.backup.restored == nil)
        pass(hours: 1)
        try store.restore(undo)
        #expect(store.library.decks == after.decks && store.library.order == after.order)
        #expect(store.versions(of: card).map(\.id) == laterVersions.map(\.id))
        #expect(open().library == store.library)
    }

    @Test func theBinHasAsManyDaysLeftAsItHadThen() throws {
        var store = open()
        store.deleteCard(store.decks[0].cards[0].id)
        pass(days: 10)
        store = open()
        let backup = try #require(backups.first)
        #expect(store.binnedItems.first.map(store.daysLeft) == 20)
        pass(days: 40)
        store = open()
        #expect(store.binnedItems.isEmpty)
        try store.restore(backup)
        #expect(store.binnedItems.first.map(store.daysLeft) == 20)
    }

    @Test func nothingChangesIfABackupCannotBeRead() async throws {
        var store = open()
        store.finishReview()
        pass(days: 1)
        store = open()
        let backup = try #require(backups.first)
        try Data("not json".utf8).write(to: backup.library)
        let library = store.library, saved = try Data(contentsOf: url)
        #expect(await store.backupSummaries().isEmpty)
        #expect(throws: (any Error).self) { try store.restore(backup) }
        #expect(store.library == library)
        #expect(try Data(contentsOf: url) == saved)
        #expect(backups == [backup])
    }

    @Test func savedColorsComeBackToo() throws {
        settings.set("#112233", forKey: SavedColors.storageKey)
        open().finishReview()
        pass(days: 1)
        let store = open(), backup = try #require(backups.first)
        settings.removeObject(forKey: SavedColors.storageKey)
        try store.restore(backup)
        #expect(settings.string(forKey: SavedColors.storageKey) == "#112233")
        try store.restore(try #require(backups.first))
        #expect(settings.string(forKey: SavedColors.storageKey) == nil)

        // One from before settings were kept leaves them alone.
        settings.set("#445566", forKey: SavedColors.storageKey)
        try FileManager.default.removeItem(at: backup.folder.appending(path: "settings.json"))
        try store.restore(backup)
        #expect(settings.string(forKey: SavedColors.storageKey) == "#445566")
    }

    @Test func theTutorsInstructionsComeBackToo() throws {
        settings.set("Be brief.", forKey: TutorPrompt.storageKey)
        open().finishReview()
        pass(days: 1)
        let store = open(), backup = try #require(backups.first), file = backup.folder.appending(path: "settings.json")
        settings.removeObject(forKey: TutorPrompt.storageKey)
        try store.restore(backup)
        #expect(settings.string(forKey: TutorPrompt.storageKey) == "Be brief.")
        // The one made just before had the standard ones.
        try store.restore(try #require(backups.first))
        #expect(settings.string(forKey: TutorPrompt.storageKey) == nil)

        // One from before there were any leaves them alone.
        settings.set("Be thorough.", forKey: TutorPrompt.storageKey)
        try Data(##"{"savedColors": "#112233"}"##.utf8).write(to: file)
        try store.restore(backup)
        #expect(settings.string(forKey: TutorPrompt.storageKey) == "Be thorough.")
    }

    /// The look of the settings' own deck is in the library, and whether Claude is on beside it.
    @Test func theSettingsDeckAndClaudesSwitchComeBackToo() throws {
        let style = CardStyle(card: RGB(0x224466), typeface: .mono)
        var store = open()
        store.setStyle(style, forDeck: Deck.settingsID)
        store.setPainting(Artwork(id: 7, imageID: "x", title: "Haystacks", artistTitle: "Claude Monet"), forDeck: Deck.settingsID)
        store.settingsReveal = 0.48
        settings.set(false, forKey: Tutor.claudeKey)
        pass(days: 1)
        store = open()
        let backup = try #require(backups.first), tutor = Tutor(store: store, key: TutorKey(service: suite), settings: settings)
        #expect(!tutor.isClaudeOn)
        store.setStyle(CardStyle(), forDeck: Deck.settingsID)
        store.setPainting(nil, forDeck: Deck.settingsID)
        store.settingsReveal = 3
        #expect(store.settingsReveal == 1)
        tutor.isClaudeOn = true
        try store.restore(backup)
        #expect(store.settingsDeck.style == style && store.settingsDeck.painting?.title == "Haystacks" && store.settingsReveal == 0.48)
        #expect(!tutor.isClaudeOn && settings.object(forKey: Tutor.claudeKey) as? Bool == false)
        // It's not one of the learner's decks, so it isn't studied, counted or shown to Claude.
        #expect(!store.decks.contains { $0.id == Deck.settingsID } && store.deck(Deck.settingsID) == nil)
    }

    @Test func restoringLeavesLightOrDarkModeAlone() throws {
        settings.set("dark", forKey: Appearance.storageKey)
        open().finishReview()
        pass(days: 1)
        let store = open(), backup = try #require(backups.first), file = backup.folder.appending(path: "settings.json")
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("dark"))
        settings.set("light", forKey: Appearance.storageKey)
        try store.restore(backup)
        #expect(settings.string(forKey: Appearance.storageKey) == "light")
        // The first backups with settings had it.
        try Data(##"{"appearance": "dark", "savedColors": "#112233"}"##.utf8).write(to: file)
        try store.restore(backup)
        #expect(settings.string(forKey: Appearance.storageKey) == "light" && settings.string(forKey: SavedColors.storageKey) == "#112233")
    }

    @Test func chatsWithTheTutorComeBackToo() async throws {
        var chat = TutorChat(title: "Trees", model: "m", startedOn: clock.now)
        chat.messages = [.init(sender: .you, text: "Why?", date: clock.now)]
        var store = open()
        store.finishReview()
        store.chats.save(chat)
        settings.set(TutorModel.neon.rawValue, forKey: TutorModel.storageKey)
        settings.set(5.0, forKey: TutorSpending.limitKey)
        pass(days: 1)
        store = open()
        let backup = try #require(backups.first)
        store.chats.delete(chat.id)
        store.chats.save(TutorChat(title: "Later", model: "m", startedOn: clock.now))
        settings.removeObject(forKey: TutorModel.storageKey)
        settings.set(0.0, forKey: TutorSpending.limitKey)
        // The way one from another Mac is brought over.
        let fetched = try backup.fetched()
        defer { try? FileManager.default.removeItem(at: fetched.folder.deletingLastPathComponent()) }
        try store.restore(fetched)
        #expect(store.chats.all == [chat] && open().chats.all == [chat])
        #expect(TutorModel.current(in: settings) == .neon && settings.double(forKey: TutorSpending.limitKey) == 5)

        // One from before there were any chats leaves them.
        try FileManager.default.removeItem(at: backup.chats)
        try store.restore(backup)
        #expect(store.chats.all == [chat])
    }

    @Test func aBackupFromBeforeAnyChatWasWrittenHasNone() throws {
        open().finishReview()
        pass(days: 1)
        let store = open(), backup = try #require(backups.first)
        store.chats.save(TutorChat(title: "Later", model: "m", startedOn: clock.now))
        try store.restore(backup)
        #expect(store.chats.all.isEmpty)
        try store.restore(try #require(backups.first))
        #expect(store.chats.all.map(\.title) == ["Later"])
    }

    /// The list is only as wide as what's in it, so without any backups it squeezed this onto three lines.
    @Test func theMessageForNoBackupsIsOnOneLine() async throws {
        FontLibrary.registerBundledFonts()
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 480, height: 600), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: BackupPicker().environment(LibraryStore(fileURL: nil, settings: settings)))
        window.orderBack(nil)
        defer { window.close() }
        // It's there once the backups have been looked for, which takes longer while other tests start.
        for _ in 0..<100 where window.control("No backups yet") == nil { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(100))
        let message = try #require(window.control("No backups yet")).frame
        #expect(message.height < 1.5 * TextStyle.titleLarge.lineHeight)
        #expect(abs(message.midX - window.frame.midX) < 1)
    }

    @Test func aLibraryKeptInMemoryHasNone() async {
        #expect(await LibraryStore(fileURL: nil).backupSummaries().isEmpty)
    }
}

/// Copies to a folder that stands in for one in iCloud Drive, from one or two Macs.
@MainActor
final class BackupFolderTests {
    /// A Mac's copy of the app, with a library and settings of its own.
    private final class Mac {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let suite = UUID().uuidString
        let settings: UserDefaults
        var now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 14, hour: 10))!

        init() { settings = UserDefaults(suiteName: suite)! }

        func open() -> LibraryStore {
            LibraryStore(fileURL: folder.appending(path: "library.json"), settings: settings, now: { [unowned self] in now })
        }

        func pass(days: Int = 0, hours: Int = 0) {
            now = Calendar.current.date(byAdding: DateComponents(day: days, hour: hours), to: now)!
        }

        deinit {
            try? FileManager.default.removeItem(at: folder)
            UserDefaults().removePersistentDomain(forName: suite)
        }
    }

    private let cloud = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var root: URL { cloud.appending(path: BackupCopies.folderName) }
    private let old = Mac()

    init() throws { try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true) }

    deinit { try? FileManager.default.removeItem(at: cloud) }

    private func contents(_ folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    private var copies: [Backup] { contents(root).flatMap { BackupStore.backups(in: $0) }.sorted { $0.date < $1.date } }

    private func becomes(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(30)) }
        return condition()
    }

    @Test func theLatestOfEachDayIsKept() async throws {
        var store = old.open()
        store.finishReview()
        try store.chooseBackupFolder(cloud)
        #expect(await becomes { store.backupFolder.copiedOn == old.now && copies.count == 1 })
        #expect(store.backupFolder.name == cloud.lastPathComponent && !store.backupFolder.hasProblem)

        old.pass(hours: 2)
        _ = store.createDeck("Before quitting")
        store.prepareToQuit()
        #expect(copies.map(\.date) == [old.now])
        #expect(try copies[0].read() == store.library)
        // A screen that saves after that is caught too.
        old.pass(hours: 1)
        store.write([Block(.title, "Last words")], on: .front, of: store.decks[0].cards[0].id)
        #expect(copies.map(\.date) == [old.now])
        #expect(try copies[0].read() == store.library)

        old.pass(days: 1)
        store = old.open()
        #expect(await becomes { copies.count == 2 && store.backupFolder.copiedOn == old.now })
        // Nothing is left behind.
        #expect(contents(root).count == 1 && contents(contents(root)[0]).count == 2)
    }

    @Test func aNewMacGetsEverythingBackAndLeavesTheOldOnesAlone() async throws {
        let store = old.open(), card = store.decks[0].cards[0].id
        var indented = Block(.bullet, "Or max")
        indented.level = 1
        store.write([
            Block(.title, "What is a heap?"), Block(.code, "  import heapq\nheapq.heappush(h, 3)"),
            Block(.strong, "Always complete", decoration: .focus), Block(.body, "A tree in an array."),
            Block(.bullet, "Min first"), indented
        ], on: .front, of: card)
        store.setStyle(CardStyle(card: RGB(0xDEE8FC), font: RGB(0x1F3F8F), canvas: RGB(0xC9D8C0), typeface: .mono), forDeck: store.decks[0].id)
        store.setPainting(Artwork(id: 7, imageID: "a", title: "Haystacks", artistTitle: "Claude Monet"), forDeck: store.decks[0].id)
        store.recordReview(of: card, rating: .good, comesBack: false)
        old.settings.set("#112233", forKey: SavedColors.storageKey)
        try store.chooseBackupFolder(cloud)
        #expect(await becomes { copies.count == 1 })
        let kept = copies

        // The new one is only opened later, and its sample decks are changed first.
        let new = Mac()
        new.now = old.now
        new.pass(days: 3)
        let fresh = new.open()
        _ = fresh.createDeck("Trying it out")
        try fresh.chooseBackupFolder(cloud)
        #expect(await becomes { copies.count == 2 })
        let found = await fresh.backupsFromOtherMacs()
        #expect(found.backups.count == 1 && found.unreadable == 0)
        let summary = try #require(found.backups.first)
        #expect(summary.mac?.isEmpty == false && summary.mac?.contains(/[0-9A-F]{8}$/) == false)

        try await fresh.restore(summary)
        #expect(fresh.library == store.library)
        #expect(fresh.card(card)?.front == store.card(card)?.front && fresh.card(card)?.front.count == 6)
        #expect(fresh.versions(of: card).map(\.id) == store.versions(of: card).map(\.id))
        #expect(new.settings.string(forKey: SavedColors.storageKey) == "#112233")
        #expect(new.open().library == store.library)

        // Months of its own backups later, the old Mac's are still there.
        for _ in 0..<20 {
            new.pass(days: 7)
            let store = new.open()
            #expect(await becomes { store.backupFolder.copiedOn == new.now })
        }
        #expect(kept.allSatisfy(copies.contains))
        #expect(copies.count < 20)
    }

    @Test func theAppsOwnFolderCanBeChosenToo() async throws {
        let store = old.open()
        store.finishReview()
        try store.chooseBackupFolder(cloud)
        #expect(await becomes { copies.count == 1 })
        let new = Mac(), fresh = new.open()
        try fresh.chooseBackupFolder(root)
        #expect(await fresh.backupsFromOtherMacs().backups.count == 1)
        // Its samples were never changed, so there's nothing to copy.
        #expect(contents(root).count == 1)
    }

    @Test func aFolderThatIsGoneIsReportedUntilAnotherIsChosen() async throws {
        let store = old.open()
        store.finishReview()
        try store.chooseBackupFolder(cloud)
        #expect(await becomes { copies.count == 1 })
        try FileManager.default.removeItem(at: cloud)
        store.prepareToQuit()
        #expect(store.backupFolder.hasProblem && store.backupFolder.isChosen)
        // The settings' tile has a dot for it.
        let home = HomeView(studyToday: { _ in }, study: { _, _ in }, openSettings: {}).environment(store)
        #expect(try await Snapshot.draw(home, CGSize(width: 1300, height: 1500), .light, name: "backup-problem").colors > 3)
        // Backups on this Mac carry on.
        old.pass(days: 1)
        let next = old.open()
        #expect(await becomes { next.backupFolder.hasProblem })
        #expect(await next.backupSummaries().count == 1)

        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        try next.chooseBackupFolder(cloud)
        #expect(await becomes { !next.backupFolder.hasProblem && copies.count == 1 })
    }

    @Test func oneThatCannotBeReadIsCountedAndChangesNothing() async throws {
        let store = old.open()
        store.finishReview()
        try store.chooseBackupFolder(cloud)
        #expect(await becomes { copies.count == 1 })
        let new = Mac(), fresh = new.open()
        try fresh.chooseBackupFolder(cloud)
        let summary = try #require(await fresh.backupsFromOtherMacs().backups.first)
        try Data("half".utf8).write(to: summary.backup.library)
        let library = fresh.library
        await #expect(throws: (any Error).self) { try await fresh.restore(summary) }
        #expect(fresh.library == library)
        let found = await fresh.backupsFromOtherMacs()
        #expect(found.backups.isEmpty && found.unreadable == 1)
    }

    @Test func stoppingLeavesTheFolderAsItIs() async throws {
        let store = old.open()
        store.finishReview()
        try store.chooseBackupFolder(cloud)
        #expect(await becomes { copies.count == 1 })
        store.backupFolder.forget()
        old.pass(days: 1)
        let next = old.open()
        next.prepareToQuit()
        #expect(!next.backupFolder.isChosen && !next.backupFolder.hasProblem && copies.count == 1)
    }
}
