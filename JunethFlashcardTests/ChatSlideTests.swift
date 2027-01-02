import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

@MainActor
struct ChatSlideTests {
    private typealias Step = SidewaysScroll.Step

    /// What a swipe does, and how many of its steps what's under the pointer got.
    private func swipe(_ steps: [Step]) -> (actions: [SidewaysScroll.Action], passed: [Bool]) {
        var scroll = SidewaysScroll()
        let results = steps.map { scroll.take($0) }
        return (results.flatMap(\.actions), results.map(\.passes))
    }

    @Test func aSwipeToTheSideIsNotAScroll() {
        let (actions, passed) = swipe([
            Step(phase: .began, x: 1, time: 1), Step(phase: .changed, x: 9, y: 2, time: 1.01), Step(phase: .changed, x: 20, y: 30, time: 1.02),
            Step(phase: .ended, time: 1.03), Step(momentum: .began, x: 12, time: 1.04)
        ])
        // What's under it hears of the beginning and the end, but doesn't move.
        #expect(passed == [true, false, false, true, false])
        #expect(actions.prefix(3) == [.start, .pull(10), .pull(20)])
        guard case .end(let speed) = actions.last else { Issue.record("It has no end"); return }
        #expect(speed > 900)
    }

    @Test func aScrollStaysAScroll() {
        let scroll = [Step(phase: .began, y: 1, time: 1), Step(phase: .changed, x: 2, y: 9, time: 1.01), Step(phase: .changed, x: 40, y: 1, time: 1.02), Step(phase: .ended, time: 1.03), Step(momentum: .began, y: 9, time: 1.04)]
        #expect(swipe(scroll).actions.isEmpty && swipe(scroll).passed.allSatisfy(\.self))
        // Nor does one that starts beside the panel do anything, wherever it goes.
        let outside = [Step(phase: .began, x: 9, time: 1, isInside: false), Step(phase: .changed, x: 30, time: 1.01), Step(phase: .ended, time: 1.02)]
        #expect(swipe(outside).actions.isEmpty && swipe(outside).passed.allSatisfy(\.self))
    }

    @Test func fingersThatStopHaveNoSpeed() {
        #expect(swipe([Step(phase: .began, x: 30, time: 1), Step(phase: .changed, x: 30, time: 1.01), Step(phase: .ended, time: 1.5)]).actions.last == .end(0))
    }

    @Test func aWheelTurnsOnce() {
        let (actions, passed) = swipe([Step(x: 5, time: 1), Step(x: 9, time: 1.1), Step(x: 1, y: 4, time: 1.2), Step(x: -5, time: 2)])
        #expect(actions == [.flick(5), .flick(-5)] && passed == [false, false, true, false])
    }

    @Test func theListFollowsTheFingers() {
        let slide = ChatSlide()
        slide.startPull()
        slide.pull(by: -0.3)
        #expect(slide.share == 0 && !slide.hasList)
        slide.pull(by: 0.3)
        #expect(slide.hasList && abs(slide.place(of: .chat(turn: 0)) - 0.3) < 0.001 && abs(slide.place(of: .list) + 0.7) < 0.001)
        slide.endPull(at: 0)
        #expect(!slide.isListShown && slide.share == 0)
        // A quick one doesn't have to go far.
        slide.startPull()
        slide.pull(by: 0.2)
        slide.endPull(at: 2)
        #expect(slide.isListShown && slide.share == 1)
        slide.startPull()
        slide.pull(by: 3)
        #expect(slide.share == 1)
        slide.pull(by: -0.7)
        slide.endPull(at: 0)
        #expect(!slide.isListShown)
    }

    @Test func aNewChatComesInFromTheLeft() async throws {
        let kit = try TutorKit(FakeGemini(.says("Hi."))), slide = ChatSlide()
        kit.tutor.follow(nil)
        // It's new already.
        slide.startNew(kit.tutor)
        #expect(slide.turn == 0 && slide.leaving == nil)
        await kit.ask("Hello")
        let old = kit.tutor.conversation
        slide.startNew(kit.tutor)
        #expect(slide.leaving?.conversation === old && kit.tutor.conversation !== old)
        #expect(slide.place(of: .chat(turn: 0)) == 0 && slide.place(of: .chat(turn: 1)) == -1)
        slide.pass()
        #expect(slide.place(of: .chat(turn: 0)) == 1 && slide.place(of: .chat(turn: 1)) == 0)
    }
}

/// A swipe over a window, as tests can't put fingers on a trackpad.
private final class Swipe: NSEvent {
    private var target: NSWindow?
    private var (place, step) = (CGPoint.zero, SidewaysScroll.Step())

    static func over(_ window: NSWindow, at place: CGPoint, _ step: SidewaysScroll.Step) -> Swipe {
        let swipe = Swipe()
        (swipe.target, swipe.place, swipe.step) = (window, place, step)
        return swipe
    }

    override var type: NSEvent.EventType { .scrollWheel }
    override var window: NSWindow? { target }
    override var windowNumber: Int { target?.windowNumber ?? 0 }
    override var locationInWindow: NSPoint { place }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
    override var phase: NSEvent.Phase { step.phase }
    override var momentumPhase: NSEvent.Phase { step.momentum }
    override var scrollingDeltaX: CGFloat { step.x }
    override var scrollingDeltaY: CGFloat { step.y }
    override var deltaX: CGFloat { step.x }
    override var deltaY: CGFloat { step.y }
    override var deltaZ: CGFloat { 0 }
    override var hasPreciseScrollingDeltas: Bool { true }
    override var isDirectionInvertedFromDevice: Bool { true }
    override var timestamp: TimeInterval { step.time }
    override var cgEvent: CGEvent? { nil }
}

extension TypingTests {
    /// - Parameter isHeld: Leaves the fingers down.
    func swipe(_ distance: CGFloat, on screen: StudyScreen, isHeld: Bool = false) async throws {
        // The middle of the panel, from the window's bottom left.
        let place = CGPoint(x: 1020, y: 450)
        let steps = 12, start = ProcessInfo.processInfo.systemUptime
        for step in 0..<steps {
            NSApp.sendEvent(Swipe.over(screen.window, at: place, .init(phase: step == 0 ? .began : .changed, x: distance / CGFloat(steps), time: start + Double(step) / 60)))
            try await Task.sleep(for: .milliseconds(16))
        }
        if !isHeld { NSApp.sendEvent(Swipe.over(screen.window, at: place, .init(phase: .ended, time: start + Double(steps) / 60))) }
    }

    @Test func theListOfChatsSlidesIn() async throws {
        defer { window.close() }
        let kit = try TutorKit(FakeGemini(.says("One."), .says("Two."))), store = kit.store, deck = store.createDeck("Graphs").id
        store.addCards([CardText(front: [Block(.title, "How long does BFS take?")], back: [Block(.title, "O(V + E)")])], toDeck: deck)
        let screen = try await StudyScreen(store: store, deck: deck, tutor: kit.tutor)
        defer { screen.window.close() }
        try await screen.press("j", code: 38, .command)
        try await screen.settle(700)
        kit.tutor.attach(.deck(deck))
        await kit.ask("Quiz me")
        #expect(await screen.becomes { screen.find("New chat") != nil })
        let first = kit.tutor.conversation.id, menu = try #require(screen.find("Earlier chats")).frame

        // With the button, and back.
        try await screen.click("Earlier chats")
        #expect(await screen.becomes { screen.find("Back to the chat")?.frame == menu && screen.find("New chat") == nil })
        try await screen.click("Back to the chat")
        #expect(await screen.becomes { screen.find("Earlier chats")?.frame == menu && screen.find("Back to the chat") == nil })

        // With the fingers, which it follows.
        try await swipe(160, on: screen, isHeld: true)
        #expect(await screen.becomes { abs((screen.find("Earlier chats")?.frame.minX ?? 0) - menu.minX - 160) < 2 })
        try await swipe(-160, on: screen)
        #expect(await screen.becomes { screen.find("Earlier chats")?.frame == menu })
        try await swipe(330, on: screen)
        #expect(await screen.becomes { screen.find("Back to the chat")?.frame == menu })
        try await swipe(-330, on: screen)
        #expect(await screen.becomes { screen.find("Back to the chat") == nil && screen.find("Earlier chats")?.frame == menu })

        // A new one takes its place, with the keyboard in the box as it was.
        try await screen.click("Message to the tutor")
        try await screen.click("New chat")
        #expect(await screen.becomes { kit.tutor.conversation.id != first && screen.find("Earlier chats")?.frame == menu && screen.find("New chat")?.isEnabled != false })
        try await screen.settle(600)
        try await screen.press("h")
        #expect(await screen.becomes { kit.tutor.conversation.draft == "h" })

        // An earlier one from the list, which is read where it's left off.
        try await screen.click("Earlier chats")
        #expect(await screen.becomes { screen.find("Back to the chat")?.frame == menu })
        // The deck on the study screen has the same name.
        let list = screen.window.convertFromScreen(menu)
        try await screen.settle(400)
        try await screen.click(at: CGPoint(x: list.midX + 120, y: 900 - list.midY + 48))
        #expect(await screen.becomes { kit.tutor.conversation.id == first && screen.find("Back to the chat") == nil })
    }
}
