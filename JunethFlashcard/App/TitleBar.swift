import SwiftUI

/// The strip along the top of the window that the traffic lights share with each screen's top bar.
///
/// The numbers are those of a standard macOS toolbar, the same as Safari's: the lights start 19 points
/// from the top and left of the window, and everything beside them is centred on the same line.
nonisolated enum TitleBar {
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

    /// Pins a top bar over a scroll view, whose content fades away as it passes underneath.
    func topBar(@ViewBuilder _ bar: () -> some View) -> some View {
        contentMargins(.top, TitleBar.height)
            // The system effect is a frosted strip with a line under it.
            .scrollEdgeEffectHidden(true, for: .top)
            .mask(TopBarFade())
            .contentShape(TopBarCutout())
            .overlay(alignment: .top) { bar().frame(height: TitleBar.height) }
    }
}

/// Hides everything level with the traffic lights, then eases in to full strength just below the bar.
private struct TopBarFade: View {
    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.35),
                    .init(color: .black.opacity(0.15), location: 0.52),
                    .init(color: .black.opacity(0.5), location: 0.68),
                    .init(color: .black.opacity(0.85), location: 0.84),
                    .init(color: .black, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: TitleBar.height + Spacing.lg)
            Color.black
        }
    }
}

/// Leaves out the bar, so content that has faded away can't be clicked.
private struct TopBarCutout: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        Path(rect.divided(atDistance: TitleBar.height, from: .minYEdge).remainder)
    }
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
