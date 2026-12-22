import AppKit
import SwiftUI

extension View {
    /// Calls `action` when the mouse is pressed anywhere else in this view's window. The click still reaches
    /// whatever is under it. Other windows, such as the colour picker, don't count.
    ///
    /// - Parameter ignored: An area to leave out, in global coordinates.
    func onClickOutside(ignoring ignored: CGRect, perform action: @escaping () -> Void) -> some View {
        background(ClickOutside(ignored: ignored, action: action).accessibilityHidden(true))
    }
}

private struct ClickOutside: NSViewRepresentable {
    let ignored: CGRect
    let action: () -> Void

    func makeNSView(context: Context) -> MonitorView { MonitorView() }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.ignored = ignored
        view.action = action
    }

    static func dismantleNSView(_ view: MonitorView, coordinator: ()) { view.stop() }

    final class MonitorView: NSView {
        var ignored = CGRect.zero
        var action: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                self?.handle(event)
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func handle(_ event: NSEvent) {
            guard let window, event.window === window, let content = window.contentView else { return }
            let point = event.locationInWindow
            // SwiftUI's global space starts at the top left of the window, AppKit's at the bottom left.
            let global = CGPoint(x: point.x, y: content.frame.height - point.y)
            guard !bounds.contains(convert(point, from: nil)), !ignored.contains(global) else { return }
            action()
        }
    }
}
