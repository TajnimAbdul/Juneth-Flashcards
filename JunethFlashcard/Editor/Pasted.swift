import AppKit
import UniformTypeIdentifiers

/// What's on the pasteboard, as a card can take it.
enum Pasted {
    /// Copied from a card.
    case blocks([Block])
    case images([Data])
    /// Along with the link as it was copied.
    case video(Video, String)
    case text(String)

    /// The first ones are kept as they are, so they go before TIFF, which the system adds to all of them.
    private static let imageTypes: [NSPasteboard.PasteboardType] = [UTType.png, .jpeg, .heic, .gif, .webP, .tiff].map { .init($0.identifier) }

    init?(_ board: NSPasteboard) {
        if let data = board.data(forType: .cardBlocks), let blocks = try? JSONDecoder().decode([Block].self, from: data), !blocks.isEmpty {
            self = .blocks(blocks)
            return
        }
        let files = Self.imageFiles(on: board).compactMap { try? Data(contentsOf: $0) }
        let string = board.string(forType: .string)
        if !files.isEmpty {
            self = .images(files)
        } else if Self.isImage(string, on: board), let type = board.availableType(from: Self.imageTypes), let data = board.data(forType: type) {
            self = .images([data])
        } else if let string {
            self = Video(link: string).map { .video($0, string) } ?? .text(string)
        } else {
            return nil
        }
    }

    static func isAvailable(on board: NSPasteboard) -> Bool {
        board.availableType(from: [.string, .cardBlocks] + imageTypes) != nil || !imageFiles(on: board).isEmpty
    }

    private static func imageFiles(on board: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier]]
        return board.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }

    /// Text copied from an app such as Excel comes with a picture of itself. An image copied from a website comes with
    /// its address, and nothing else that's text.
    private static func isImage(_ string: String?, on board: NSPasteboard) -> Bool {
        guard let string = string?.trimmingCharacters(in: .whitespacesAndNewlines), !string.isEmpty else { return true }
        return !string.contains(where: \.isWhitespace) && URL(string: string)?.scheme?.isEmpty == false
    }
}

extension NSPasteboard.PasteboardType {
    static let cardBlocks = Self("me.abdul.tajnim.JunethFlashcard.blocks")
}

extension NSPasteboard {
    /// Whole blocks, and what they say for other apps.
    func write(_ blocks: [Block]) {
        clearContents()
        let item = NSPasteboardItem()
        if let data = try? JSONEncoder().encode(blocks) { item.setData(data, forType: .cardBlocks) }
        item.setString(blocks.copied, forType: .string)
        writeObjects([item])
    }

    /// Puts an image on it as it's saved, and as TIFF for apps that only take that.
    func write(_ image: Data, named file: String) {
        clearContents()
        let item = NSPasteboardItem()
        if let type = UTType(filenameExtension: (file as NSString).pathExtension) { item.setData(image, forType: .init(type.identifier)) }
        if let tiff = NSImage(data: image)?.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        writeObjects([item])
    }
}
