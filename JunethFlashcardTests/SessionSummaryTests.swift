import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

/// The cards that are shown once everything is reviewed. One at a time, so other tests don't have to wait for the drawing.
@MainActor
@Suite(.serialized)
struct SessionSummaryTests {
    /// Far enough apart to be told from each other in a picture.
    private static let hues: [CGFloat] = [0.02, 0.15, 0.35, 0.6, 0.85]

    /// The hues that show on the card once a review is done, of decks with a painting each. The best known deck comes
    /// first. In the decks in `new`, no card has been rated yet.
    private func huesShown(decks count: Int, new: Set<Int> = []) async throws -> Set<Int> {
        // Already on the disk, so they aren't downloaded.
        let folder = URL.cachesDirectory.appending(path: "Paintings"), names = (0..<count).map { _ in UUID().uuidString }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { for name in names { try? FileManager.default.removeItem(at: folder.appending(path: "\(name).jpg")) } }
        for (index, name) in names.enumerated() {
            try painting(Self.hues[index]).write(to: folder.appending(path: "\(name).jpg"))
        }

        let decks = (0..<max(1, count)).map { index in
            let isNew = new.contains(index)
            return Deck(title: "Deck \(index + 1)", cards: [
                Card(question: "Q", answer: "A", mastery: Mastery(level: isNew ? 0 : 6 - index), dueOn: .distantPast, reviewedOn: isNew ? nil : .now),
            ])
        }
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString)/library.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try JSONEncoder().encode(Library(decks: decks, folders: [])).write(to: file)
        let store = LibraryStore(fileURL: file)
        for (index, name) in names.enumerated() {
            let artwork = Artwork(id: index, imageID: name, title: "Haystacks", artistTitle: "Claude Monet")
            store.setPainting(artwork, forDeck: decks[index].id)
            // Read now, so it's there from the start.
            #expect(await ArtworkImages.shared.backdrop(of: artwork) != nil)
        }
        store.finishReview()

        let view = SessionSummary().environment(store).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.surfaceCard)
        let image = try await Snapshot.draw(view, CGSize(width: 720, height: 320), .light, name: "wrapped-\(count)\(new.isEmpty ? "" : "-new")")
        // Every 8 points is enough to find a painting, which shows about 40 of those at the least.
        let scale = image.pixelsWide / 720
        var found: [Int: Int] = [:]
        for x in stride(from: 0, to: 320, by: 8) {
            for y in stride(from: 0, to: 320, by: 8) {
                guard let color = image.colorAt(x: x * scale, y: y * scale)?.usingColorSpace(.sRGB), color.saturationComponent > 0.4,
                      let index = Self.hues.firstIndex(where: { abs($0 - color.hueComponent) < 0.05 }) else { continue }
                found[index, default: 0] += 1
            }
        }
        return Set(found.filter { $0.value > 20 }.keys)
    }

    private func painting(_ hue: CGFloat) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: 120, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(NSColor(hue: hue, saturation: 0.75, brightness: 0.75, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        let image = try #require(context.makeImage())
        return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    /// None of them is hidden by the others.
    @Test(arguments: 0...4) func everyPaintingShows(count: Int) async throws {
        #expect(try await huesShown(decks: count) == Set(0..<count))
    }

    @Test func onlyTheBestKnownFourAreInThePile() async throws {
        #expect(try await huesShown(decks: 5) == [0, 1, 2, 3])
    }

    /// Finished early, a review can leave a deck that's never been studied.
    @Test func aPaintingNeverStudiedIsLeftOut() async throws {
        #expect(try await huesShown(decks: 3, new: [1]) == [0, 2])
    }

    /// A hairline takes the colour that fills most of the edge, and not the average with what else is there or with
    /// what's further in or cropped off.
    @Test func theEdgeColorIsTheOneThereIsMostOf() async throws {
        let context = try #require(CGContext(
            data: nil, width: 400, height: 150, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        func fill(_ color: RGB, _ rect: CGRect) {
            context.setFillColor(CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1))
            context.fill(rect)
        }
        // At 4:3, only the middle 200 is left.
        fill(RGB(0xFFFFFF), CGRect(x: 0, y: 0, width: 400, height: 150))
        fill(RGB(0x204080), CGRect(x: 90, y: 0, width: 220, height: 150))
        fill(RGB(0xE04020), CGRect(x: 100, y: 0, width: 60, height: 150))
        fill(RGB(0x20E040), CGRect(x: 130, y: 30, width: 140, height: 90))
        let image = try #require(context.makeImage()), edge = try #require(await image.edgeColor(aspect: 4 / 3))
        #expect(abs(edge.red - 32 / 255) < 0.02 && abs(edge.green - 64 / 255) < 0.02 && abs(edge.blue - 128 / 255) < 0.02)
        // Light enough to be seen on it.
        let line = try #require(await image.hairline(aspect: 4 / 3))
        #expect(line.luminance > edge.luminance + 0.2 && line.blue > line.green && line.green > line.red)
    }

    /// It has the colours of the cards before it, also in the app's other appearance.
    @Test(arguments: [ColorScheme.light, .dark]) func theQueueCompleteCardLooksLikeTheDecksCards(scheme: ColorScheme) async throws {
        var style = CardStyle()
        (style.card, style.font, style.typeface) = (RGB(0x1F3F8F), RGB(0xFDF6C6), .mono)
        let size = CGSize(width: 680, height: 300), deck = Deck(title: "Graphs", style: style, cards: [Card(question: "Q", answer: "A", dueOn: .now)])
        let image = try await Snapshot.draw(QueueCompleteCard(style: style, restart: {}).padding(20), size, scheme, name: "complete")
        let card = try await Snapshot.draw(Flashcard(card: deck.cards[0], deck: deck, isFlipped: false).padding(20), size, scheme, name: "card")
        // Near the right edge, where neither has anything on it.
        let place = (x: image.pixelsWide * 15 / 16, y: image.pixelsHigh / 2)
        let color = try #require(image.colorAt(x: place.x, y: place.y)), blue = color.blueComponent
        #expect(color == card.colorAt(x: place.x, y: place.y))
        #expect(blue > color.redComponent + 0.2)
        // The button is in the colour of the font.
        #expect((0..<image.pixelsHigh).contains { (image.colorAt(x: image.pixelsWide / 10, y: $0)?.redComponent ?? 0) > 0.9 })
        _ = try await Snapshot.draw(QueueCompleteCard(style: CardStyle(), restart: {}).padding(20), size, scheme, name: "complete-plain")
    }
}
