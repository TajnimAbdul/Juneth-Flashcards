import AppKit
import SwiftUI

/// Where the pages of the tutor's panel are: the list of earlier chats is to the left of the chat, and so is a new chat
/// as it comes in. They move as the card's history does in the inspector.
@Observable
final class ChatSlide {
    /// A chat on its way out, to the right.
    struct Leaving {
        let turn: Int
        let conversation: Conversation
    }

    private(set) var isListShown: Bool
    /// Whether any of the list can be seen.
    private(set) var hasList: Bool
    /// How much of the list is in the panel, from 0 to 1.
    private(set) var share: CGFloat
    /// Goes up with each new chat that slides in, so that it's another page than the one it takes the place of.
    private(set) var turn = 0
    private(set) var leaving: Leaving?
    /// How far the new chat has come, from 0 to 1.
    private(set) var passed: CGFloat = 1

    /// Counts what moved the list, as only the end of the last one says that it's still.
    @ObservationIgnored private var moves = 0
    @ObservationIgnored private var isMoving = false
    /// How the list follows the fingers. They may take it while it's moving, and it shouldn't jump to them then.
    @ObservationIgnored private var following: Animation?

    init(isListShown: Bool = false) { (self.isListShown, hasList, share) = (isListShown, isListShown, isListShown ? 1 : 0) }

    enum Page: Equatable {
        case list
        case chat(turn: Int)
    }

    /// How far a page is from the middle of the panel, in widths of it. It's further right the higher it is.
    func place(of page: Page) -> CGFloat {
        switch page {
        case .list: share - 1
        case .chat(let turn): turn == self.turn ? share + passed - 1 : share + passed
        }
    }

    func showList(_ isShown: Bool) {
        isListShown = isShown
        if isShown { hasList = true }
        moves += 1
        isMoving = true
        let move = moves
        withAnimation(Motion.queue) { share = isShown ? 1 : 0 } completion: { [self] in
            guard move == moves else { return }
            isMoving = false
            hasList = isListShown
        }
    }

    // MARK: Fingers

    func startPull() {
        following = isMoving ? .interactiveSpring(duration: 0.12) : nil
        moves += 1
        isMoving = false
    }

    /// - Parameter distance: In widths of the panel, to the right.
    func pull(by distance: CGFloat) {
        let next = min(1, max(0, share + distance))
        guard next != share else { return }
        hasList = true
        withAnimation(following) { share = next }
    }

    /// Goes where the fingers were heading.
    /// - Parameter speed: In widths of the panel a second.
    func endPull(at speed: CGFloat) { showList(share + speed * 0.2 > 0.5) }

    // MARK: New chats

    func startNew(_ tutor: Tutor) {
        let last = tutor.conversation
        tutor.startNew()
        guard tutor.conversation !== last else { return }
        leaving = Leaving(turn: turn, conversation: last)
        passed = 0
        turn += 1
    }

    /// Moves the new chat in, once it's there beside the old one.
    func pass() {
        let turn = turn
        withAnimation(Motion.queue) { passed = 1 } completion: { [self] in
            if turn == self.turn { leaving = nil }
        }
    }
}

/// Puts a page where it is. It alone follows the slide, so the page itself isn't worked out again for every step.
struct ChatPlace: ViewModifier {
    let slide: ChatSlide
    let page: ChatSlide.Page
    let width: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let place = slide.place(of: page)
        content
            .offset(x: reduceMotion ? 0 : place * width)
            .opacity(reduceMotion ? 1 - min(1, abs(place)) : 1)
    }
}

/// Tells scrolling sideways from scrolling up and down, once for each time the fingers are put down.
nonisolated struct SidewaysScroll {
    struct Step {
        var phase: NSEvent.Phase = []
        var momentum: NSEvent.Phase = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var time: TimeInterval = 0
        /// Whether the pointer is over the panel.
        var isInside = true
    }

    enum Action: Equatable {
        case start
        case pull(CGFloat)
        /// In points a second.
        case end(CGFloat)
        /// A mouse's wheel, which has no beginning or end.
        case flick(CGFloat)
    }

    /// `nil` until it's clear.
    private var isSideways: Bool? = false
    private var (sumX, sumY): (CGFloat, CGFloat) = (0, 0)
    private var speed: CGFloat = 0
    private var last: TimeInterval = 0

    private static let leastDistance: CGFloat = 3

    /// - Returns: What to do, and whether what's under the pointer still gets to scroll.
    mutating func take(_ step: Step) -> (actions: [Action], passes: Bool) {
        // What's left of a swipe once the fingers are up belongs to it.
        if !step.momentum.isEmpty { return ([], isSideways != true) }
        if step.phase.isEmpty {
            guard step.isInside, abs(step.x) > abs(step.y) else { return ([], true) }
            defer { last = step.time }
            // One turn of a wheel comes in many parts.
            return (step.time - last > 0.25 ? [.flick(step.x)] : [], false)
        }
        if step.phase.contains(.ended) || step.phase.contains(.cancelled) {
            guard isSideways == true else { return ([], true) }
            // It passes, as what's under it was told of the beginning.
            return ([.end(step.time - last > 0.1 ? 0 : speed)], true)
        }
        if step.phase.contains(.began) || step.phase.contains(.mayBegin) {
            (isSideways, sumX, sumY, speed, last) = (step.isInside ? nil : false, 0, 0, 0, step.time)
        }
        guard isSideways != false else { return ([], true) }
        var actions: [Action] = [], distance = step.x
        if isSideways == nil {
            (sumX, sumY) = (sumX + step.x, sumY + step.y)
            guard hypot(sumX, sumY) >= Self.leastDistance else { return ([], true) }
            isSideways = abs(sumX) > abs(sumY)
            guard isSideways == true else { return ([], true) }
            actions.append(.start)
            distance = sumX
        }
        let duration = step.time - last
        if duration > 0 { speed = speed == 0 ? step.x / duration : 0.5 * speed + 0.5 * step.x / duration }
        last = step.time
        return (actions + [.pull(distance)], step.phase.contains(.began))
    }
}

extension View {
    /// Scrolling sideways anywhere on it brings the list of chats in, or takes it away. SwiftUI has nothing for that, and a
    /// scroll view under the pointer would keep it.
    func slidesSideways(_ slide: ChatSlide) -> some View { background(SidewaysCatcher(slide: slide).accessibilityHidden(true)) }
}

private struct SidewaysCatcher: NSViewRepresentable {
    let slide: ChatSlide

    func makeNSView(context: Context) -> MonitorView { MonitorView() }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.slide = slide
        // It isn't while the settings are over it.
        view.isEnabled = context.environment.isEnabled
    }

    static func dismantleNSView(_ view: MonitorView, coordinator: ()) { view.stop() }

    final class MonitorView: NSView {
        var slide: ChatSlide?
        var isEnabled = true
        private var scroll = SidewaysScroll()
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                self?.passes(event) ?? true ? event : nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func passes(_ event: NSEvent) -> Bool {
            guard let slide, let window, event.window === window, bounds.width > 0 else { return true }
            let (actions, passes) = scroll.take(.init(
                phase: event.phase, momentum: event.momentumPhase, x: event.scrollingDeltaX, y: event.scrollingDeltaY, time: event.timestamp,
                isInside: isEnabled && bounds.contains(convert(event.locationInWindow, from: nil))
            ))
            for action in actions {
                switch action {
                case .start: slide.startPull()
                case .pull(let distance): slide.pull(by: distance / bounds.width)
                case .end(let speed): slide.endPull(at: speed / bounds.width)
                case .flick(let distance): if (distance > 0) != slide.isListShown { slide.showList(distance > 0) }
                }
            }
            return passes
        }
    }
}
