import SwiftUI
import Testing
@testable import JunethFlashcard

@MainActor
struct RightAnswerTests {
    /// Only a right answer counts.
    @Test func theChatSaysWhichMessageWasRight() async throws {
        let store = LibraryStore(fileURL: nil), deck = store.createDeck("Graphs")
        let card = store.addCards([CardText(front: [Block(.title, "How long does BFS take?")], back: [Block(.title, "O(n + m)")])], toDeck: deck.id)[0]
        let one = store.topic(named: "big O"), two = store.topic(named: "edges")
        let server = FakeGemini(), kit = try TutorKit(server, store: store)
        func result(_ topic: Topic, _ grade: String) -> (name: String, arguments: String) {
            ("record_topic_result", MemoryTools.json(["topic_id": .string(topic.id.uuidString), "result": .string(grade), "question": "What is it?"]))
        }
        var right: String? { kit.tutor.conversation.chat.messages.first { $0.id == kit.tutor.conversation.rightAnswer }?.text }
        kit.tutor.follow(card)
        // Before the tutor has asked anything, it's refused.
        server.add(.calls(result(one, "right")))
        server.add(.says("What does big O mean?"))
        await kit.ask("Hi")
        for grade in ["wrong", "partly"] {
            server.add(.calls(result(one, grade)))
            server.add(.says("Not quite."))
            await kit.ask("The exact time")
        }
        #expect(kit.tutor.conversation.rightAnswer == nil)
        server.add(.calls(result(one, "right"), result(two, "right")))
        server.add(.says("Yes."))
        await kit.ask("An upper bound")
        #expect(right == "An upper bound")
    }

    // MARK: The letters

    @Test func theLettersTakeThePaintingsColours() async throws {
        let context = try #require(CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        for (x, color) in [(0, RGB(0x10306A)), (200, RGB(0xF9E08A))] {
            context.setFillColor(color.nsColor.cgColor)
            context.fill(CGRect(x: x, y: 0, width: 200, height: 300))
        }
        let colors = await (try #require(context.makeImage())).vividColors()
        #expect(colors.count >= 2)
        // The light one couldn't be read on a light chat.
        let readable = LetterHop.readable(colors, on: .white)
        #expect(!readable.isEmpty && readable.allSatisfy { $0.luminance < 0.72 })
    }

    @Test func theLettersHopOneAfterAnother() {
        let hop = LetterHop(colors: [])
        var now = 10.0
        #expect(!hop.isOver(at: now, letters: 20))
        hop.advance(to: now, letters: 20)
        #expect(hop.moving(at: now, letters: 20) == 0..<1)
        while now < 10.3 { now += 1 / 60; hop.advance(to: now, letters: 20) }
        #expect(hop.pose(of: 0, at: now).y < -3 && hop.pose(of: 19, at: now) == LetterHop.Pose())
        while now < 12 { now += 1 / 60; hop.advance(to: now, letters: 20) }
        #expect(hop.isOver(at: now, letters: 20) && hop.moving(at: now, letters: 20) == nil)
        // More is written, and only that hops.
        #expect(!hop.isOver(at: now, letters: 30))
        hop.advance(to: now, letters: 30)
        #expect(hop.moving(at: now, letters: 30)?.lowerBound == 20)
    }

    @Test func aLongAnswerDoesNotTakeLong() {
        let hop = LetterHop(colors: [])
        var now = 0.0
        while !hop.isOver(at: now, letters: 3000), now < 20 { now += 1 / 60; hop.advance(to: now, letters: 3000) }
        #expect(now < 6, "\(now)")
    }

    @Test func aHopEndsWhereItBegan() {
        #expect(LetterHop.pose(at: 0, lean: 0.1) == LetterHop.Pose() && LetterHop.pose(at: 1, lean: 0.1) == LetterHop.Pose())
        let poses = (0...200).map { LetterHop.pose(at: Double($0) / 200, lean: 0.1) }
        #expect(poses.map(\.y).min()! < -10.9 && poses.map(\.y).min()! > -LetterHop.room + 4)
        for (one, next) in zip(poses, poses.dropFirst()) { #expect(abs(one.y - next.y) < 0.5 && abs(one.height - next.height) < 0.03) }
    }

    /// The question of a card that's thrown at the chat has them too, in the air and nowhere else.
    @Test func theLettersOfAQuestionTakeThem() throws {
        let text = "hint", times = TypedQuestion.times(of: text), font = NSFont.systemFont(ofSize: 20)
        let letters = text.map { TypedLetters.Letter(text: NSAttributedString(string: String($0), attributes: [.font: font, .foregroundColor: NSColor.black]), color: .black) }
        let view = TypedLetters(letters, times: times, colors: [RGB(0xFF0000).nsColor], foot: { CGPoint(x: 10 + 15 * CGFloat($0), y: 40) }, reach: { _ in }, finish: {})
        view.frame = CGRect(x: 0, y: 0, width: 80, height: 60)
        /// How much of it can be seen, and how much of that is red.
        func seen(at time: Double) throws -> (all: Int, red: Int) {
            view.now = time
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let colors = (0..<image.pixelsWide).flatMap { x in (0..<image.pixelsHigh).compactMap { image.colorAt(x: x, y: $0) } }.filter { $0.alphaComponent > 0.5 }
            return (colors.count, colors.filter { $0.redComponent > 0.5 && $0.greenComponent < 0.3 }.count)
        }
        #expect(try seen(at: times[0]) == (0, 0))
        let first = try seen(at: times[0] + LetterHop.duration * 0.45), landed = try seen(at: times[3] + LetterHop.duration)
        #expect(first.red > 10 && landed.red == 0 && landed.all > 100, "\(first) \(landed)")
    }
}
