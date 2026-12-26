import AppKit
import MCP
import Testing
import UniformTypeIdentifiers
@testable import JunethFlashcard

/// The system has an old type of the same name.
private typealias Picture = JunethFlashcard.Picture

/// Images made up for tests.
enum TestImage {
    static func cgImage(_ width: Int, _ height: Int, isClear: Bool = false, gray: CGFloat = 0.5) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: (isClear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue
        )!
        context.setFillColor(CGColor(red: gray, green: 0.4, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: isClear ? height / 2 : height))
        return context.makeImage()!
    }

    static func data(_ width: Int, _ height: Int, as type: UTType = .png, orientation: Int = 1, isClear: Bool = false, gray: CGFloat = 0.5) -> Data {
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, cgImage(width, height, isClear: isClear, gray: gray), [kCGImagePropertyOrientation: orientation] as CFDictionary)
        CGImageDestinationFinalize(destination)
        return data as Data
    }
}

/// Never the learner's own clipboard.
@MainActor
final class TestBoard {
    let board = NSPasteboard(name: .init(UUID().uuidString))
    isolated deinit { board.releaseGlobally() }

    init(_ contents: [NSPasteboard.PasteboardType: Data] = [:], string: String? = nil) {
        board.clearContents()
        let item = NSPasteboardItem()
        for (type, data) in contents { item.setData(data, forType: type) }
        if let string { item.setString(string, forType: .string) }
        board.writeObjects([item])
    }
}

struct PictureSizeTests {
    private func frame(_ width: Int, _ height: Int, _ size: Picture.Size) -> CGSize {
        Picture(file: "a", width: width, height: height, size: size).frame(in: 500)
    }

    @Test func fillIsAWideBandWhateverTheShape() {
        for (width, height) in [(1000, 1000), (3000, 200), (40, 900)] { #expect(frame(width, height, .fill) == CGSize(width: 500, height: 250)) }
    }

    @Test func fitShowsAllOfItInTheSameHeight() {
        #expect(frame(1000, 1000, .fit) == CGSize(width: 250, height: 250))
        #expect(frame(2000, 500, .fit) == CGSize(width: 500, height: 125))
        #expect(frame(500, 1000, .fit) == CGSize(width: 125, height: 250))
        // A small one isn't blown up.
        #expect(frame(60, 30, .fit) == CGSize(width: 60, height: 30))
    }

    @Test func largeIsAsWideAsTheCard() {
        #expect(frame(1000, 1000, .large) == CGSize(width: 500, height: 500))
        #expect(frame(1000, 2000, .large) == CGSize(width: 500, height: 1000))
    }
}

struct VideoLinkTests {
    @Test(arguments: [
        ("https://www.youtube.com/watch?v=hWelS7nCObo", nil), ("youtube.com/watch?list=x&v=hWelS7nCObo&t=90s", 90),
        (" https://youtu.be/hWelS7nCObo?si=abc&t=75 \n", 75), ("https://m.youtube.com/shorts/hWelS7nCObo", nil),
        ("https://www.youtube.com/live/hWelS7nCObo?t=1h2m3s", 3723), ("https://www.youtube.com/embed/hWelS7nCObo?start=5", 5),
        ("https://music.youtube.com/watch?v=hWelS7nCObo", nil)
    ] as [(String, Int?)]) func readsEveryKindOfLink(link: String, start: Int?) throws {
        let video = try #require(Video(link: link))
        #expect(video.id == "hWelS7nCObo" && video.start == start)
        #expect(Video(link: video.link.absoluteString) == video)
    }

    @Test(arguments: [
        "https://www.youtube.com/", "https://www.youtube.com/@someone", "https://www.youtube.com/watch?v=short", "https://vimeo.com/hWelS7nCObo",
        "Watch https://youtu.be/hWelS7nCObo", "https://youtube.com.example.com/watch?v=hWelS7nCObo", "javascript://youtu.be/hWelS7nCObo", "hWelS7nCObo", ""
    ]) func leavesEverythingElseAlone(text: String) { #expect(Video(link: text) == nil) }
}

struct PictureFileTests {
    @Test func keepsWhatItCanAsItCame() throws {
        for type in [UTType.png, .jpeg, .heic] {
            let data = TestImage.data(300, 200, as: type), file = try #require(PictureFile(data))
            #expect(file.data == data && file.width == 300 && file.height == 200 && Picture.isFile(file.name))
            #expect(PictureFile(data)?.name == file.name)
        }
    }

    @Test func changesTheRest() throws {
        let tiff = try #require(PictureFile(TestImage.data(300, 200, as: .tiff)))
        #expect(tiff.name.hasSuffix(".png") && tiff.width == 300)
        let big = try #require(PictureFile(TestImage.data(6000, 1500)))
        #expect(big.width == 3000 && big.height == 750)
        // A photo taken on its side is turned the right way up.
        let turned = try #require(PictureFile(TestImage.data(300, 200, as: .jpeg, orientation: 6)))
        #expect(turned.width == 200 && turned.height == 300 && turned.name.hasSuffix(".jpg"))
        #expect(PictureFile(Data("Not an image".utf8)) == nil)
    }

    @Test func decodesOnlyAsWideAsItsNeeded() throws {
        #expect(PictureFile.image(TestImage.data(2000, 3000), width: 1000)?.width == 1000)
        #expect(PictureFile.image(TestImage.data(400, 100), width: 1000)?.width == 400)
    }
}

@MainActor
struct PastingTests {
    private let editor = PageEditor(Card(dueOn: .now), side: .front)
    private var kinds: [Block.Kind] { editor.page.blocks.map(\.kind) }

    private func paste(_ board: TestBoard) {
        editor.board = board.board
        withExtendedLifetime(board) { editor.paste() }
    }

    @Test func anImageGoesUnderTheTitleAndIsSelected() throws {
        editor.type("Heaps")
        paste(TestBoard([.png: TestImage.data(300, 200)]))
        #expect(kinds == [.title, .image] && editor.page.index == 1)
        let picture = try #require(editor.selectedPicture?.picture)
        #expect(picture.width == 300 && picture.height == 200 && picture.size == .fit)
        #expect(editor.pictures.data(of: picture) == TestImage.data(300, 200))
        // Typing goes on below it.
        editor.type("After")
        #expect(kinds == [.title, .image, .body] && editor.page.block.text.string == "After")
        #expect(editor.selectedPicture == nil)
        editor.undo()
        editor.undo()
        #expect(kinds == [.title])
    }

    @Test func imagesTakeTheEmptyLineOrGoBelowOneWithText() {
        editor.type("Title\nLine")
        paste(TestBoard([.png: TestImage.data(30, 20)]))
        #expect(kinds == [.title, .body, .image])
        // A selected image isn't replaced.
        paste(TestBoard([.png: TestImage.data(40, 20)]))
        #expect(kinds == [.title, .body, .image, .image] && editor.page.block.picture?.width == 40)
        editor.leaveBlock()
        paste(TestBoard([.png: TestImage.data(50, 20)]))
        #expect(kinds == [.title, .body, .image, .image, .image])
    }

    @Test func imagesFromAWebsiteAndFromTheFinder() throws {
        // Copied from a website, with its address.
        paste(TestBoard([.tiff: TestImage.data(30, 20, as: .tiff)], string: "https://example.com/a.png"))
        #expect(kinds == [.title, .image])
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = [folder.appending(path: "one.png"), folder.appending(path: "two.jpg")]
        try TestImage.data(60, 20).write(to: files[0])
        try TestImage.data(70, 20, as: .jpeg).write(to: files[1])
        let board = TestBoard()
        board.board.clearContents()
        board.board.writeObjects(files.map { $0 as NSURL })
        #expect(Pasted.isAvailable(on: board.board))
        paste(board)
        #expect(editor.page.blocks.compactMap(\.picture?.width) == [30, 60, 70])
    }

    @Test func textWithAPictureOfItselfIsText() {
        paste(TestBoard([.tiff: TestImage.data(30, 20, as: .tiff)], string: "One\tTwo"))
        #expect(kinds == [.title] && editor.page.block.text.string == "One\tTwo")
    }

    @Test func aLinkBecomesAVideoAndUndoingLeavesTheText() {
        editor.type("Title\n")
        let link = "https://youtu.be/hWelS7nCObo?t=10"
        paste(TestBoard(string: link))
        #expect(kinds == [.title, .video] && editor.page.block.video == Video(link: link))
        editor.undo()
        #expect(kinds == [.title, .body] && editor.page.block.text.string == link)
        editor.redo()
        #expect(kinds == [.title, .video])
    }

    @Test func aLinkInCodeOrAmongWordsStaysText() {
        editor.type("Title\n")
        editor.type("```")
        paste(TestBoard(string: "https://youtu.be/hWelS7nCObo"))
        #expect(kinds == [.title, .code] && editor.page.block.text.string == "https://youtu.be/hWelS7nCObo")
        editor.leaveBlock()
        paste(TestBoard(string: "See https://youtu.be/hWelS7nCObo"))
        #expect(kinds == [.title, .code, .body])
    }

    @Test func aCopiedImageCanBePastedAgain() throws {
        paste(TestBoard([.jpeg: TestImage.data(30, 20, as: .jpeg)]))
        let board = TestBoard(), file = editor.page.block.picture?.file
        editor.board = board.board
        editor.copyBlock()
        #expect(board.board.data(forType: .tiff) != nil)
        paste(board)
        #expect(editor.page.blocks.compactMap(\.picture?.file) == [file, file])
        paste(TestBoard(string: "https://youtu.be/hWelS7nCObo"))
        editor.board = board.board
        editor.copyBlock()
        #expect(board.board.string(forType: .string) == "https://www.youtube.com/watch?v=hWelS7nCObo")
    }

    @Test func resizingAndRemovingAreStepsToUndo() throws {
        paste(TestBoard([.png: TestImage.data(30, 20)]))
        let id = editor.page.focus
        editor.resize(id, to: .large)
        #expect(editor.page.block.picture?.size == .large)
        editor.remove(id)
        #expect(kinds == [.title])
        editor.undo()
        #expect(editor.page.blocks.last?.picture?.size == .large)
        editor.undo()
        #expect(editor.page.blocks.last?.picture?.size == .fit)
    }
}

extension NSPasteboard.PasteboardType {
    static let jpeg = Self(UTType.jpeg.identifier)
}

struct MediaPageTests {
    private let picture = Picture(file: String(repeating: "a", count: 32) + ".png", width: 10, height: 10)

    private func page(_ blocks: [Block], at index: Int, caret: Int = 0) -> Page {
        var page = Page(blocks)
        page.select(caret..<caret, in: page.blocks[index].id)
        return page
    }

    @Test func backspaceAndDeleteSelectAnImageBeforeTakingIt() {
        var above = page([Block(.title, "T"), .image(picture), Block(.body, "Below")], at: 2)
        above.pressBackspaceAtStart()
        #expect(above.blocks.count == 3 && above.index == 1)
        above.pressBackspaceAtStart()
        #expect(above.blocks.map(\.kind) == [.title, .body] && above.index == 0)

        for title in ["T", ""] {
            var below = page([Block(.title, title), .image(picture)], at: 0, caret: title.count)
            below.pressDeleteAtEnd()
            #expect(below.blocks.count == 2 && below.index == 1)
            below.pressDeleteAtEnd()
            #expect(below.blocks.map(\.kind) == [.title])
        }
        var blank = page([Block(.title, "T"), Block(.body), .image(picture)], at: 1)
        blank.pressDeleteAtEnd()
        #expect(blank.blocks.map(\.kind) == [.title, .image] && blank.index == 1)
    }

    @Test func anImageIsNeverTheTitle() {
        #expect([Block.image(picture)].titled.map(\.kind) == [.title, .image])
        var moved = page([Block(.title, "T"), Block(.body, "B"), .image(picture)], at: 0)
        moved.move(moved.blocks[2].id, to: 0)
        #expect(moved.blocks.map(\.kind) == [.title, .image, .body])
    }

    @Test func aCardWithOnlyAnImageIsntBlank() {
        var card = Card(dueOn: .now)
        card[.front] = [Block(.title), .image(picture), Block(.body)]
        #expect(!card.isBlank && card.front.map(\.kind) == [.title, .image] && card.title == "Image")
        card[.front] = [Block(.title), .video(Video(link: "youtu.be/hWelS7nCObo")!)]
        #expect(!card.isBlank && card.title == "Video")
    }

    @Test func theHistoryKeepsImagesAndTheirSizes() throws {
        let image = Block.image(picture), title = Block(.title, "T")
        var large = image
        large.picture?.size = .large
        let first = [title, image], second = [title, large], third = [title, Block.video(Video(link: "youtu.be/hWelS7nCObo")!), large]
        for (old, new) in [([title], first), (first, second), (second, third), (third, [title])] {
            let changes = BlockChange.between(old, new)
            let saved = try JSONDecoder().decode([BlockChange].self, from: JSONEncoder().encode(changes))
            var blocks = old
            #expect(saved.allSatisfy { $0.apply(to: &blocks) } && blocks == new)
        }
        #expect(BlockChange.between(first, second).count == 1)
        #expect(!CardText(front: first).isSame(as: CardText(front: second)))
        #expect(MarkedPage(second, since: first).marks == [image.id: .restyled])
        #expect(MarkedPage([title], since: first).marks == [image.id: .removed])
    }

    @Test func cardsFromBeforeImagesAreStillRead() throws {
        let old = #"{"id":"6A6E5C0B-6D1B-4C3E-9B57-111111111111","kind":"separator","text":{"runs":[]},"level":0,"weight":"heavy"}"#
        let block = try JSONDecoder().decode(Block.self, from: Data(old.utf8))
        #expect(block.weight == .heavy && block.picture == nil && block.video == nil)
        let style = #"{"kind":"body","level":0}"#
        #expect(try JSONDecoder().decode(BlockChange.Style.self, from: Data(style.utf8)).picture == nil)
    }
}

@MainActor
final class PictureStoreTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let cloud = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let suites = [UUID().uuidString, UUID().uuidString]
    private let files = FileManager.default

    deinit {
        for folder in [folder, cloud] { try? FileManager.default.removeItem(at: folder) }
        for suite in suites { UserDefaults().removePersistentDomain(forName: suite) }
    }

    private func open(_ mac: Int = 0) -> LibraryStore {
        LibraryStore(fileURL: folder.appending(path: "\(mac)/library.json"), settings: UserDefaults(suiteName: suites[mac])!)
    }

    private func names(_ folder: URL) -> Set<String> { Set((try? files.contentsOfDirectory(atPath: folder.path)) ?? []) }

    private func age(_ file: URL) throws {
        try files.setAttributes([.modificationDate: Date.now.addingTimeInterval(-200_000)], ofItemAtPath: file.path)
    }

    private func addImage(_ gray: CGFloat, to store: LibraryStore) throws -> (picture: Picture, card: Card.ID) {
        let picture = try #require(store.pictures.add(TestImage.data(60, 40, gray: gray)))
        let card = store.decks[0].cards[0].id
        store.write([Block(.title, "Q"), .image(picture)], on: .front, of: card)
        return (picture, card)
    }

    @Test func anImageIsKeptOnceAndIsThereAtTheNextLaunch() async throws {
        let store = open(), (picture, card) = try addImage(0.1, to: store)
        #expect(store.pictures.add(TestImage.data(60, 40, gray: 0.1)) == picture)
        #expect(names(try #require(store.pictures.folder)) == [picture.file])
        let next = open()
        #expect(next.card(card)?.front.last?.picture == picture)
        #expect(await next.pictures.load(picture)?.width == 60)
        #expect(await next.pictures.load(Picture(file: "gone.png", width: 1, height: 1)) == nil)
    }

    @Test func onlyImagesThatNothingNamesAreTidiedAway() throws {
        let store = open(), images = try #require(store.pictures.folder), library = images.deletingLastPathComponent()
        let old = try addImage(0.1, to: store).picture, current = try addImage(0.2, to: store).picture
        let unnamed = try #require(store.pictures.add(TestImage.data(60, 40, gray: 0.3)))
        let justPasted = try #require(store.pictures.add(TestImage.data(60, 40, gray: 0.4)))
        for picture in [old, current, unnamed] { try age(images.appending(path: picture.file)) }
        // The first is only on an old version of the card.
        PictureStore.tidyUp(images, namedIn: library)
        #expect(names(images) == [old.file, current.file, justPasted.file])

        // And now only in a backup.
        let backup = library.appending(path: "backups/2026-01-01T000000Z")
        try files.createDirectory(at: backup, withIntermediateDirectories: true)
        try files.moveItem(at: library.appending(path: "history"), to: backup.appending(path: "history"))
        PictureStore.tidyUp(images, namedIn: library)
        #expect(names(images).contains(old.file))
        try files.removeItem(at: backup)
        PictureStore.tidyUp(images, namedIn: library)
        #expect(names(images) == [current.file, justPasted.file])

        // Pasting one again starts its time over.
        _ = store.pictures.add(TestImage.data(60, 40, gray: 0.3))
        PictureStore.tidyUp(images, namedIn: library)
        #expect(names(images).contains(unnamed.file))
    }

    @Test func nothingIsTidiedAwayIfAFileCantBeRead() throws {
        let store = open(), images = try #require(store.pictures.folder), library = images.deletingLastPathComponent()
        let unnamed = try #require(store.pictures.add(TestImage.data(60, 40)))
        try age(images.appending(path: unnamed.file))
        let locked = library.appending(path: "locked.json")
        try Data("{}".utf8).write(to: locked)
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        PictureStore.tidyUp(images, namedIn: library)
        #expect(names(images) == [unnamed.file])
    }

    @Test func aNewMacGetsTheImagesTooAndEachIsCopiedOnce() async throws {
        try files.createDirectory(at: cloud, withIntermediateDirectories: true)
        let store = open(), (picture, card) = try addImage(0.1, to: store)
        try store.chooseBackupFolder(cloud)
        let root = cloud.appending(path: BackupCopies.folderName)
        func shared() -> URL { root.appending(path: names(root).first ?? "").appending(path: "images") }
        for _ in 0..<100 where store.backupFolder.copiedOn == nil { try await Task.sleep(for: .milliseconds(30)) }
        #expect(names(shared()) == [picture.file])
        let second = try addImage(0.2, to: store).picture
        store.prepareToQuit()
        #expect(names(shared()) == [picture.file, second.file] && !store.backupFolder.hasProblem)

        let fresh = open(1)
        try fresh.chooseBackupFolder(cloud)
        let summary = try #require(await fresh.backupsFromOtherMacs().backups.first)
        try await fresh.restore(summary)
        #expect(fresh.card(card)?.front.last?.picture == second)
        // The old version needs its image as well.
        #expect(names(try #require(fresh.pictures.folder)) == [picture.file, second.file])
        #expect(fresh.pictures.data(of: picture) == TestImage.data(60, 40, gray: 0.1))
    }

    @Test func restoringABackupBringsBackItsImages() throws {
        let store = open(), (picture, card) = try addImage(0.1, to: store)
        store.write([Block(.title, "No image")], on: .front, of: card)
        let library = folder.appending(path: "0/library.json")
        let backups = BackupStore(library: library, history: folder.appending(path: "0/history"))
        store.write([Block(.title, "Q"), .image(picture)], on: .front, of: card)
        let backup = try backups.make(at: .now, settings: BackedUpSettings(from: UserDefaults(suiteName: suites[0])!))
        store.write([Block(.title, "Gone again")], on: .front, of: card)
        try store.restore(backup)
        #expect(store.card(card)?.front.last?.picture == picture)
        #expect(store.pictures.data(of: picture) != nil)
    }
}

/// What Claude can do with images and videos.
@MainActor
struct ConnectorMediaTests {
    private let store = LibraryStore(fileURL: nil)
    private var card: Card { store.decks[0].cards[0] }

    private func run(_ tool: String, _ arguments: [String: Value]) -> ToolReply {
        LibraryTools(store: store).run(ToolCall(tool: tool, arguments: arguments))
    }

    private func edit(_ front: Value) -> ToolReply {
        run("edit_card", ["card_id": .string(card.id.uuidString), "revision": .int(card.revision), "front": front])
    }

    @Test func writingBackWhatWasReadKeepsThem() throws {
        let picture = try #require(store.pictures.add(TestImage.data(60, 40)))
        var fill = picture
        fill.size = .fill
        store.write([Block(.title, "Q"), .image(fill), .video(Video(link: "https://youtu.be/hWelS7nCObo?t=9")!)], on: .front, of: card.id)
        let old = card
        #expect(!edit(CardFormat.value(card.front)).isError)
        #expect(card == old)
        // Resizing and moving keep the block it was.
        #expect(!edit([["kind": "title", "text": "Q"], ["kind": "video", "url": "https://youtu.be/hWelS7nCObo?t=9"], ["kind": "image", "file": .string(picture.file), "size": "large"]]).isError)
        #expect(card.front.map(\.id) == [old.front[0].id, old.front[2].id, old.front[1].id])
        #expect(card.front[2].picture?.size == .large && card.front[2].picture?.width == 60)
    }

    @Test(arguments: [
        ([["kind": "image", "file": "made-up.png"]], "no image made-up.png"),
        ([["kind": "image"]], "no file"),
        ([["kind": "video", "url": "https://example.com"]], "YouTube"),
        ([["kind": "video"]], "YouTube"),
        ([["kind": "body", "text": "x", "size": "fit"]], "only an image"),
        ([["kind": "body", "text": "x", "url": "youtu.be/hWelS7nCObo"]], "only a video"),
        ([["kind": "video", "url": "youtu.be/hWelS7nCObo", "text": "x"]], "can only have")
    ] as [([Value], String)]) func refusesWhatTheyCantHave(blocks: [Value], reason: String) {
        let old = card, reply = edit(.array([["kind": "title", "text": "Q"]] + blocks))
        #expect(reply.isError && reply.text.contains(reason), "\(reply.text)")
        #expect(card == old)
    }
}
