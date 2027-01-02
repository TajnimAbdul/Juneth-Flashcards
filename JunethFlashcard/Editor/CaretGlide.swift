import AppKit

/// Slides a text view's caret along its line, after a letter that's already there. On a card and in the tutor's box.
/// On another line, or where the pointer has put it, it's there at once.
final class CaretGlide {
    /// True while the caret is put somewhere that it didn't get to by typing.
    private var isJumping = false
    /// True while the app types. The last event can then be anything, such as the end of a drag.
    private var isTyping = false
    private var observation: NSKeyValueObservation?

    /// The system's own caret is a view, which it moves along with the text.
    /// - Parameter view: Anything that has been added to the text view.
    func follow(_ view: NSView, in text: NSTextView) {
        guard let caret = view as? NSTextInsertionIndicator else { return }
        observation = caret.observe(\.frame, options: [.old, .new]) { [weak self, weak text] caret, change in
            guard let old = change.oldValue, let new = change.newValue else { return }
            MainActor.assumeIsolated {
                guard let self, let text, old != new else { return }
                self.move(caret, from: old, to: new, in: text)
            }
        }
    }

    /// Puts the caret straight where a change leaves it.
    func jump<Result>(_ change: () -> Result) -> Result {
        let was = isJumping
        isJumping = true
        defer { isJumping = was }
        return change()
    }

    /// Has the caret glide to where a change puts it, as if it had been typed.
    func type(_ change: () -> Void) {
        isTyping = true
        change()
        isTyping = false
    }

    private func move(_ caret: NSView, from old: CGRect, to new: CGRect, in text: NSTextView) {
        let isOnSameLine = old.height > 0 && abs(old.midY - new.midY) < 1
        let isClicked = [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(NSApp.currentEvent?.type)
        guard isOnSameLine, !isJumping, isTyping || !isClicked, text.window?.firstResponder === text else {
            // Or what's left of a slide would go on over there.
            caret.layer?.stopGliding()
            return
        }
        if old.minX != new.minX { caret.layer?.glide(from: old.minX - new.minX, duration: PageStyle.caretGlide) }
    }
}

extension CALayer {
    private static let glide = "glide "

    /// Slides sideways to where the layer already is. A slide still under way carries on underneath, so quick
    /// ones run together.
    func glide(from shift: CGFloat, duration: Double) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let spring = CASpringAnimation(perceptualDuration: duration, bounce: 0)
        spring.keyPath = "position.x"
        spring.isAdditive = true
        spring.fromValue = shift
        spring.toValue = 0
        spring.duration = spring.settlingDuration
        // A name of its own, or it would take the place of the one before.
        add(spring, forKey: "\(Self.glide)\(UUID())")
    }

    func stopGliding() {
        for key in animationKeys() ?? [] where key.hasPrefix(Self.glide) { removeAnimation(forKey: key) }
    }
}
