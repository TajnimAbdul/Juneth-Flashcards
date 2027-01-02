import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

@MainActor
struct StaringLogoTests {
    /// Around the logo, from just beside it to far away.
    private static let pointers = (0..<48).flatMap { step in
        [0.7, 1.5, 12].map { far in
            let angle = Double(step) / 48 * 2 * .pi
            return CGPoint(x: cos(angle) * far, y: sin(angle) * far)
        }
    }

    @Test func bothEyesLeanTowardsThePointer() {
        let resting = LogoPicture.resting.dots
        for pointer in Self.pointers {
            let gaze = LogoPicture.gaze(at: pointer)
            #expect(gaze.count == 2)
            for (look, dot) in zip(gaze, resting) {
                let x = pointer.x - dot.center.x, y = pointer.y - dot.center.y
                #expect(look.dx * x >= 0 && look.dy * y >= 0 && hypot(look.dx, look.dy) < 0.101, "\(pointer)")
                guard y <= 0 else {
                    // Down is only a little way, however low the pointer is.
                    #expect(look.dy <= 0.031, "\(pointer)")
                    continue
                }
                // The same way, and far enough to be seen, if a little less for what's right beside it.
                #expect(abs(look.dx * y - look.dy * x) < 0.0001 && hypot(look.dx, look.dy) > 0.04, "\(pointer)")
            }
        }
    }

    @Test func theEyesKeepClearOfTheLineAndEachOther() {
        let gap = (LogoPicture.dotSize + LogoPicture.lineWidth) / 2 + 0.05, room = StaringLogo.size.width / StaringLogo.width / 2
        for pointer in Self.pointers + [.zero, CGPoint(x: 0, y: -0.4), CGPoint(x: 0.1, y: -0.45)] {
            let picture = LogoPicture.staring(LogoPicture.gaze(at: pointer)), eyes = picture.dots.map(\.center)
            #expect(picture.line == LogoPicture.resting.line)
            #expect(hypot(eyes[0].x - eyes[1].x, eyes[0].y - eyes[1].y) > LogoPicture.dotSize, "\(pointer)")
            for eye in eyes {
                #expect(picture.line.allSatisfy { hypot($0.x - eye.x, $0.y - eye.y) >= gap }, "\(pointer)")
                #expect(abs(eye.x) + LogoPicture.dotSize / 2 < room && abs(eye.y) + LogoPicture.dotSize / 2 < room, "\(pointer)")
            }
        }
    }

    private func face(_ view: NSView?) -> Watcher? { view.flatMap { $0 as? Watcher ?? $0.subviews.lazy.compactMap(face).first } }

    /// Waits until the eyes look that way, as a new window can take a while to start moving.
    private func becomes(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(50)) }
        return condition()
    }

    /// It follows the pointer wherever that is, also outside the window, and comes to rest when that does.
    @Test func itFollowsThePointer() async throws {
        let window = NSPanel(contentRect: CGRect(x: 300, y: 300, width: 200, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        var pointer = CGPoint(x: -500, y: 400)
        window.contentView = NSHostingView(rootView: StaringLogo(color: RGB(0x333333)) { pointer })
        window.orderFrontRegardless()
        _ = await becomes { face(window.contentView) != nil }
        let eyes = try #require(face(window.contentView))
        try #require(!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        #expect(await becomes { eyes.gaze.allSatisfy { $0.dx < -0.08 } }, "\(eyes.gaze)")
        pointer = CGPoint(x: 400, y: 2000)
        // Up, as it's drawn from the top.
        #expect(await becomes { eyes.gaze.allSatisfy { $0.dy < -0.08 && abs($0.dx) < 0.02 } }, "\(eyes.gaze)")
        try await Task.sleep(for: .milliseconds(500))
        let still = eyes.gaze
        try await Task.sleep(for: .milliseconds(200))
        #expect(zip(eyes.gaze, still).allSatisfy { hypot($0.dx - $1.dx, $0.dy - $1.dy) < 0.001 })
    }

    /// Each new chat has another move, which is over after a while. Nothing of it is cut off.
    @Test func itMakesAMoveAsAChatOpens() async throws {
        try #require(!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        var moves: [LogoMove] = []
        for _ in 0..<2 {
            let window = NSPanel(contentRect: CGRect(x: 500, y: 300, width: 200, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = NSHostingView(rootView: StaringLogo(color: RGB(0x333333)) { CGPoint(x: 600, y: 2000) })
            window.orderFrontRegardless()
            func logo() -> StaringLogo.Face? { face(window.contentView) as? StaringLogo.Face }
            #expect(await becomes { logo()?.playing != nil })
            moves.append(try #require(logo()?.playing).move)
            #expect(await becomes { logo()?.playing == nil })
            try await Task.sleep(for: .milliseconds(200))
            #expect(logo()?.playing == nil)
        }
        #expect(moves[0] != moves[1])
    }

    @Test(arguments: LogoMove.allCases) func aMoveFitsInTheLargeLogo(move: LogoMove) {
        let edge = StaringLogo.size.width / StaringLogo.width / 2
        for frame in 0...Int(move.duration * 120) {
            let picture = LogoPicture.making(move, at: Double(frame) / 120, looking: LogoPicture.gaze(at: CGPoint(x: -3, y: -3)))
            #expect(picture.line.allSatisfy { max(abs($0.x), abs($0.y)) + LogoPicture.lineWidth / 2 < edge }, "\(move) at \(frame)")
            #expect(picture.dots.allSatisfy { max(abs($0.center.x), abs($0.center.y)) + LogoPicture.dotSize * $0.scale / 2 < edge }, "\(move) at \(frame)")
            // The curve that's drawn goes where the line does.
            let line = picture.path?.boundingRect ?? .null, curve = picture.curve.boundingRect
            if picture.shown == 0...1 { #expect(abs(line.minX - curve.minX) < 0.01 && abs(line.maxX - curve.maxX) < 0.01 && abs(line.minY - curve.minY) < 0.01 && abs(line.maxY - curve.maxY) < 0.01, "\(move) at \(frame)") }
        }
    }

    /// A move starts from where the eyes look, and ends there, without a jump.
    @Test(arguments: LogoMove.allCases) func aMoveTakesOverFromTheEyes(move: LogoMove) {
        for pointer in [CGPoint(x: -9, y: -4), CGPoint(x: 2, y: 9), CGPoint(x: 9, y: -9)] {
            let gaze = LogoPicture.gaze(at: pointer)
            #expect(LogoPicture.making(move, at: 0, looking: gaze) == .staring(gaze) && LogoPicture.making(move, at: move.duration, looking: gaze) == .staring(gaze))
            #expect(LogoPicture.making(move, at: move.duration / 2, looking: gaze) == .making(move, at: move.duration / 2))
            var last = LogoPicture.staring(gaze)
            for frame in 1...Int(move.duration * 120) {
                let picture = LogoPicture.making(move, at: Double(frame) / 120, looking: gaze)
                for (dot, before) in zip(picture.dots, last.dots) where dot.scale > 0.1 && before.scale > 0.1 {
                    #expect(hypot(dot.center.x - before.center.x, dot.center.y - before.center.y) < 0.07, "\(move) at \(frame)")
                    #expect(hypot(dot.center.x, dot.center.y) + LogoPicture.dotSize * dot.scale / 2 < TutorButton.size / 2 / TutorLogo.width, "\(move) at \(frame)")
                }
                last = picture
            }
        }
    }

    /// Where the dots are on the button, by what's darkest in the top half of its logo.
    @Test func theButtonsEyesFollowThePointerToo() async throws {
        let window = NSPanel(contentRect: CGRect(x: 700, y: 300, width: 100, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        defer { window.close() }
        var pointer = CGPoint(x: -2000, y: 360)
        window.contentView = NSHostingView(rootView: TutorLogo(isHovered: false) { pointer }.foregroundStyle(.black).frame(width: 52, height: 52).padding(24).background(.white))
        window.orderFrontRegardless()
        func eyes(_ name: String) throws -> CGFloat {
            let image = try Snapshot.draw(window, name: name), scale = CGFloat(image.pixelsWide) / 100
            var sum: CGFloat = 0, count: CGFloat = 0
            // The line starts a little lower.
            for y in Int(34 * scale)..<Int(42 * scale) {
                for x in 0..<image.pixelsWide where (image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < 0.5 { (sum, count) = (sum + CGFloat(x) / scale, count + 1) }
            }
            try #require(count > 0)
            return sum / count
        }
        try #require(!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        _ = await becomes { face(window.contentView) != nil }
        let watcher = try #require(face(window.contentView))
        #expect(await becomes { watcher.gaze.allSatisfy { $0.dx < -0.095 } })
        try await Task.sleep(for: .milliseconds(100))
        let left = try eyes("button-left")
        pointer = CGPoint(x: 3000, y: 360)
        #expect(await becomes { watcher.gaze.allSatisfy { $0.dx > 0.095 } })
        try await Task.sleep(for: .milliseconds(100))
        let right = try eyes("button-right")
        #expect(right - left > 3, "\(left) \(right)")
    }

    @Test(arguments: [ColorScheme.light, .dark]) func howItLooks(scheme: ColorScheme) async throws {
        let kit = try TutorKit(FakeGemini()), blue = StudyPalette(card: CardPalette(CardStyle(card: RGB(0x95C8E3), font: RGB(0x3B3A10), typeface: .sans), scheme))
        for (name, look) in [("plain", ChatLook(scheme)), ("blue", ChatLook(blue, .sans))] {
            let view = TutorPanel(tutor: kit.tutor, look: look, isWriting: .constant(false), openSettings: {}, close: {})
                .padding(12).background(look.back.mixed(with: look.ink, 0.12).color())
            #expect(try await Snapshot.draw(view, CGSize(width: 520, height: 640), scheme, name: "staring-\(name)").colors > 6)
        }
        let moves = VStack(spacing: 0) {
            ForEach(LogoMove.allCases, id: \.self) { move in
                HStack(spacing: 0) {
                    ForEach(0..<8) { step in
                        Canvas { context, size in
                            let picture = LogoPicture.making(move, at: move.duration * Double(step) / 8), scale = CGAffineTransform(translationX: size.width / 2, y: size.height / 2).scaledBy(x: 48, y: 48)
                            context.stroke(picture.curve.applying(scale), with: .foreground, lineWidth: LogoPicture.lineWidth * 48)
                            for dot in picture.dots where dot.scale > 0 {
                                let size = LogoPicture.dotSize * dot.scale
                                context.fill(Path(ellipseIn: CGRect(x: dot.center.x - size / 2, y: dot.center.y - size / 2, width: size, height: size)).applying(scale), with: .foreground)
                            }
                        }
                        .frame(width: 84, height: 84)
                    }
                }
            }
        }
        #expect(try await Snapshot.draw(moves.foregroundStyle(Color.ink).background(Color.canvas), CGSize(width: 680, height: 430), scheme, name: "staring-moves").colors > 1)
        let buttons = HStack(spacing: 20) { ForEach(0..<4) { way in TutorButton(pointer: { [CGPoint(x: -4000, y: 300), CGPoint(x: 300, y: 5000), CGPoint(x: 5000, y: 300), CGPoint(x: 300, y: -5000)][way] }) {} } }
        #expect(try await Snapshot.draw(buttons.padding(20).background(Color.canvas), CGSize(width: 320, height: 100), scheme, name: "staring-button").colors > 1)
        let faces = HStack { ForEach(0..<4) { way in StaringLogo(color: RGB(0x333333)) { [CGPoint(x: -4000, y: 300), CGPoint(x: 300, y: 5000), CGPoint(x: 5000, y: 300), CGPoint(x: 300, y: -5000)][way] } } }
        #expect(try await Snapshot.draw(faces.background(.white), CGSize(width: 560, height: 160), .light, name: "staring-ways-\(scheme)").colors > 1)
    }
}
