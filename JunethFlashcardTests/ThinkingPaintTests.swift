import AppKit
import Metal
import SwiftUI
import Testing
@testable import JunethFlashcard

@MainActor
struct ThinkingPaintTests {
    private let line = CGRect(x: 0, y: 0, width: 420, height: 22)

    private func spread(_ style: ThinkingStyle, thought: Double = 3) -> PaintSpread {
        PaintSpread(ThinkingStyles.Chosen(style: style, start: 10 - thought), start: 10, colors: [.black, .gray])
    }

    // MARK: Which one

    @Test func anAnswerKeepsItsStyleAndTheNextHasAnother() {
        let styles = ThinkingStyles(), messages = (0..<60).map { _ in UUID() }
        let chosen = messages.map { styles.style(for: $0).style }
        #expect(messages.map { styles.style(for: $0).style } == chosen)
        #expect(zip(chosen, chosen.dropFirst()).allSatisfy { $0 != $1 } && Set(chosen).count == 3)
    }

    // MARK: Colours

    /// Shades of the colour that the words have, which can all be seen on the chat.
    @Test(arguments: [ColorScheme.light, .dark]) func itIsInShadesOfTheWords(scheme: ColorScheme) {
        let look = ChatLook(scheme)
        #expect(look.shades.first == look.ink && Set(look.shades).count == 4)
        #expect(look.shades.allSatisfy { abs($0.luminance - look.sheet.luminance) > 0.35 })
    }

    /// Most paintings are dull. The letters that hop have their colours, but stronger.
    @Test func aVividColourKeepsItsHue() {
        for dull in [RGB(0x6B5A48), RGB(0x10306A), RGB(0x7F8F86), RGB(0xC9B78F), RGB(0x8C3B2E)] {
            let before = HSB(dull), after = HSB(dull.vivid)
            #expect(abs(before.hue - after.hue) < 0.001)
            #expect(after.saturation > 0.64 && after.saturation >= before.saturation && after.brightness > 0.58 && after.brightness >= before.brightness)
        }
    }

    // MARK: What's drawn

    private func moves(_ one: ThinkingPicture, _ next: ThinkingPicture) -> CGFloat {
        let drops = zip(one.drops, next.drops).map { max(abs($0.x - $1.x), abs($0.y - $1.y), abs($0.width - $1.width), abs($0.height - $1.height)) }
        let lines = [(one.line, next.line)].map { one, next in one.flatMap { one in next.map { max(abs(one.back - $0.back), abs(one.front - $0.front), abs(one.y - $0.y), abs(one.wave - $0.wave)) } } ?? 0 }
        return (drops + lines).max() ?? 0
    }

    /// The drawing turns into the answer from wherever it was just then.
    @Test(arguments: ThinkingStyle.allCases) func theAnswerBeginsWhereTheThinkingWas(style: ThinkingStyle) throws {
        for thought in stride(from: 0.9, to: 6, by: 0.37) {
            let before = ThinkingPicture.thinking(style, at: thought, age: thought), after = try #require(ThinkingPicture.answering(style, at: 0, thought: thought, line: line))
            #expect(moves(before, after) < 0.01, "\(thought)")
            #expect(before.line?.phase == after.line?.phase && before.line?.shade == after.line?.shade)
        }
    }

    @Test(arguments: ThinkingStyle.allCases) func itGrowsAndStaysNearItsRow(style: ThinkingStyle) {
        let first = ThinkingPicture.thinking(style, at: 0, age: 0)
        #expect(first.drops.allSatisfy { $0.width == 0 } && (first.line?.front ?? 0) == 0)
        for time in stride(from: 0, to: 8, by: 0.05) {
            let picture = ThinkingPicture.thinking(style, at: time, age: time)
            #expect(picture.drops.count <= 4 && picture.drops.allSatisfy { $0.x - $0.width > -2 && $0.x + $0.width < style.width + 2 && $0.y - $0.height > -9 && $0.y + $0.height < 26 })
            #expect((picture.line?.front ?? 0) <= style.width)
        }
    }

    // MARK: The letters

    /// They all come, in time and for good, and nothing is left of the drawing.
    @Test(arguments: ThinkingStyle.allCases) func everyLetterComes(style: ThinkingStyle) {
        let paint = spread(style), places = stride(from: 3, to: 420, by: 7).map { CGFloat($0) }
        var seen = [CGFloat](repeating: 0, count: places.count)
        for frame in 0...150 {
            let now = 10 + Double(frame) / 60
            paint.follow(line, room: nil, at: now)
            let opacities = places.map { paint.letter(at: $0, now: now).opacity }
            if frame == 0 { #expect(opacities.allSatisfy { $0 < 0.2 }) }
            #expect(zip(seen, opacities).allSatisfy { $1 >= $0 - 0.02 }, "\(frame)")
            seen = opacities
        }
        let end = 10 + PaintSpread.duration
        #expect(paint.isOver(at: end) && paint.picture(at: end) == nil && paint.others(at: end) == 1)
        for place in places + [900] {
            let letter = paint.letter(at: place, now: end)
            #expect(letter.opacity == 1 && letter.tint < 0.01 && abs(letter.y) < 0.01, "\(place)")
        }
    }

    /// While the answer is being written, it goes by how long the line is likely to get.
    @Test func itDoesNotStopAtTheFirstWord() {
        let paint = spread(.brushLine), word = CGRect(x: 0, y: 0, width: 20, height: 22)
        for frame in 0...30 { paint.follow(word, room: 500, at: 10 + Double(frame) / 60) }
        #expect(abs(paint.line.width - 450) < 5)
        for frame in 31...90 { paint.follow(word, room: nil, at: 10 + Double(frame) / 60) }
        #expect(abs(paint.line.width - 20) < 1)
    }

    // MARK: Drawing

    @Test func onlyThePictureIsDrawn() async throws {
        let brush = try #require(await PaintBrush()), margin = Int(PaintLayer.margin), colors = ChatLook(.light).shades
        func draw(_ picture: ThinkingPicture?) throws -> (Int, Int) -> UInt8 {
            let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 300, height: 100, mipmapped: false)
            (description.usage, description.storageMode) = ([.renderTarget, .shaderRead], .shared)
            let texture = try #require(brush.device.makeTexture(descriptor: description))
            try #require(brush.draw(picture, colors, scale: 1, into: texture)).waitUntilCompleted()
            var pixels = [UInt8](repeating: 0, count: 300 * 100 * 4)
            texture.getBytes(&pixels, bytesPerRow: 1200, from: MTLRegionMake2D(0, 0, 300, 100), mipmapLevel: 0)
            return { pixels[(($1 + margin) * 300 + $0 + margin) * 4 + 3] }
        }
        let nothing = try draw(nil)
        #expect(nothing(13, 10) == 0)
        let drop = try draw(.thinking(.softDrop, at: 2, age: 2))
        #expect(drop(13, 10) == 255 && drop(40, 10) == 0 && drop(-20, 10) == 0 && drop(13, -20) == 0)
        // Two that are close run together, and two that aren't don't.
        func between(_ distance: CGFloat) throws -> UInt8 {
            try draw(ThinkingPicture(drops: [.init(x: 20, y: 10, width: 6, height: 6), .init(x: 20 + distance, y: 10, width: 6, height: 6)]))(20 + Int(distance / 2), 10)
        }
        #expect(try between(13) == 255 && between(30) == 0)
        let line = try draw(ThinkingPicture(line: .init(back: 20, front: 200, y: 12, wave: 0, phase: 0, shade: 0)))
        #expect(line(110, 12) == 255 && line(110, 20) == 0 && line(5, 12) == 0 && line(215, 12) == 0)
    }
}
