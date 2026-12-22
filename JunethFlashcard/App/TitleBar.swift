import SwiftUI

/// The strip along the top of the window that the traffic lights share with each screen's top bar.
///
/// The numbers are those of a standard macOS toolbar, the same as Safari's: the lights start 19 points
/// from the top and left of the window, and everything beside them is centred on the same line.
enum TitleBar {
    static let height: CGFloat = 52
    static let controlHeight: CGFloat = 36
    /// Where a top bar's content starts, just past the traffic lights.
    static let contentInset: CGFloat = 96
}

extension EnvironmentValues {
    /// False in full screen, where macOS hides the traffic lights and top bars can use their space.
    @Entry var hasTrafficLights = true
}

extension View {
    /// Gives the window a title bar as tall as `TitleBar.height`, with the traffic lights centred in it.
    func standardTitleBar() -> some View { modifier(StandardTitleBar()) }
}

private struct StandardTitleBar: ViewModifier {
    @State private var hasTrafficLights = true

    func body(content: Content) -> some View {
        content
            .environment(\.hasTrafficLights, hasTrafficLights)
            .background(ToolbarInstaller { hasTrafficLights = $0 })
            // Otherwise the empty toolbar covers the top bar in full screen.
            .windowToolbarFullScreenVisibility(.onHover)
    }
}

/// AppKit places the traffic lights to suit the window's toolbar, so an empty one is enough to position them.
private struct ToolbarInstaller: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> InstallerView { InstallerView(onChange: onChange) }
    func updateNSView(_ view: InstallerView, context: Context) {}

    final class InstallerView: NSView {
        private let onChange: (Bool) -> Void

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            guard let window else { return }
            let toolbar = NSToolbar(identifier: "TitleBar")
            toolbar.allowsDisplayModeCustomization = false
            window.toolbar = toolbar
            window.toolbarStyle = .unified
            center.addObserver(self, selector: #selector(willEnterFullScreen), name: NSWindow.willEnterFullScreenNotification, object: window)
            center.addObserver(self, selector: #selector(willExitFullScreen), name: NSWindow.willExitFullScreenNotification, object: window)
        }

        @objc private func willEnterFullScreen() { onChange(false) }
        @objc private func willExitFullScreen() { onChange(true) }
    }
}
