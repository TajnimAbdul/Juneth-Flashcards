import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

@MainActor
struct TutorLogoTests {
    private func points(_ picture: LogoPicture) -> [CGPoint] { picture.line + picture.dots.map(\.center) }

    @Test(arguments: LogoMove.allCases) func aMoveStartsAndEndsAtRest(move: LogoMove) {
        #expect(LogoPicture.making(move, at: 0) == .resting && LogoPicture.making(move, at: move.duration) == .resting)
        for time in [0.004, move.duration - 0.004] {
            let picture = LogoPicture.making(move, at: time)
            #expect(zip(points(picture), points(.resting)).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 0.01 })
            #expect(picture.dots.allSatisfy { abs($0.scale - 1) < 0.02 } && picture.shown.upperBound - picture.shown.lowerBound > 0.99)
        }
    }

    /// Nothing may leave the button's glass, or jump from one picture to the next.
    @Test(arguments: LogoMove.allCases) func aMoveIsSmoothAndStaysInTheButton(move: LogoMove) {
        var last = LogoPicture.resting, farthest: CGFloat = 0
        for frame in 1...Int(move.duration * 120) {
            let picture = LogoPicture.making(move, at: Double(frame) / 120)
            let edge = TutorButton.size / 2 / TutorLogo.width
            #expect(picture.line.allSatisfy { hypot($0.x, $0.y) + LogoPicture.lineWidth / 2 < edge }, "\(move) at \(frame)")
            #expect(picture.dots.allSatisfy { hypot($0.center.x, $0.center.y) + LogoPicture.dotSize * $0.scale / 2 < edge }, "\(move) at \(frame)")
            let isSeen = picture.path != nil && last.path != nil
            if isSeen { #expect(zip(points(picture), points(last)).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 0.04 }, "\(move) at \(frame)") }
            farthest = max(farthest, zip(points(picture), points(.resting)).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0)
            last = picture
        }
        #expect(farthest > 0.15)
    }

    /// How sharply the line turns where it turns the most, for its length.
    private func sharpestTurn(_ line: [CGPoint]) -> CGFloat {
        let reach = 6
        return (reach..<line.count - reach).map { index in
            let before = line[index - reach], here = line[index], after = line[index + reach]
            let turn = atan2(after.y - here.y, after.x - here.x) - atan2(here.y - before.y, here.x - before.x)
            return abs(atan2(sin(turn), cos(turn))) / (hypot(after.x - before.x, after.y - before.y) / 2)
        }.max() ?? 0
    }

    /// Where the line is only bent, it stays as round as it was drawn. In the others, the loop opens or is pressed flat.
    @Test(arguments: [LogoMove.dizzy, .wavy]) func theLineGetsNoCorners(move: LogoMove) {
        let resting = sharpestTurn(LogoPicture.resting.line)
        for frame in 0...Int(move.duration * 120) {
            #expect(sharpestTurn(LogoPicture.making(move, at: Double(frame) / 120).line) < resting * 1.6, "\(move) at \(frame)")
        }
    }

    @Test func noMoveComesTwiceInARow() {
        var moves: [LogoMove] = []
        for _ in 0..<100 { moves.append(.next(after: moves.last)) }
        #expect(zip(moves, moves.dropFirst()).allSatisfy { $0 != $1 } && Set(moves).count == LogoMove.allCases.count)
    }

    /// It was drawn facing right.
    @Test func itFacesLeft() {
        let logo = LogoPicture.resting
        #expect(logo.line[0].x > logo.line[logo.line.count - 1].x)
    }

    @Test(arguments: [ColorScheme.light, .dark]) func howItLooks(scheme: ColorScheme) async throws {
        let strip = VStack(spacing: 8) {
            TutorButton {}
            ForEach(LogoMove.allCases, id: \.self) { move in
                HStack(spacing: 8) {
                    ForEach(0..<10) { step in
                        Canvas { LogoPicture.making(move, at: move.duration * Double(step) / 10).draw(in: $0, width: TutorLogo.width, size: $1) }
                            .frame(width: TutorButton.size, height: TutorButton.size)
                    }
                }
            }
        }
        #expect(try await Snapshot.draw(strip.foregroundStyle(Color.ink).background(Color.canvas), CGSize(width: 500, height: 320), scheme, name: "logo-moves").colors > 2)
    }

    @Test func itMovesUnderThePointer() async throws {
        let window = PointerWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.show(TutorButton {}.frame(width: 200, height: 100).background(Color.canvas))
        func picture() throws -> Data? { try Snapshot.draw(window, name: "logo-hover").tiffRepresentation }
        try await window.hover(at: CGPoint(x: 5, y: 5))
        #expect(try picture() == picture())
        try await window.hover(at: CGPoint(x: 100, y: 50))
        // The button has lit up by now, so only the logo still changes.
        try await Task.sleep(for: .milliseconds(450))
        let first = try picture()
        try await Task.sleep(for: .milliseconds(150))
        #expect(try picture() != first)
        // It makes one move, and then rests although the pointer is still there.
        try await Task.sleep(for: .seconds(1.6))
        let resting = try picture()
        try await Task.sleep(for: .milliseconds(200))
        #expect(try picture() == resting)
    }

    @Test func itIsFeltOnceEachTimeThePointerComes() async throws {
        let window = PointerWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        var taps = 0
        window.show(TutorButton(tap: { taps += 1 }) {}.frame(width: 200, height: 100))
        try await window.hover(at: CGPoint(x: 5, y: 5))
        #expect(taps == 0)
        try await window.hover(at: CGPoint(x: 100, y: 50))
        #expect(taps == 1)
        // Moving about on it isn't felt again.
        try await window.hover(at: CGPoint(x: 105, y: 52))
        #expect(taps == 1)
        try await window.hover(at: CGPoint(x: 5, y: 5))
        try await window.hover(at: CGPoint(x: 100, y: 50))
        #expect(taps == 2)
    }
}
