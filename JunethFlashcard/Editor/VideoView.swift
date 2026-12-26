import SwiftUI
import WebKit

extension EnvironmentValues {
    /// Whether the side of the card it's on is the one that's up.
    @Entry var isFaceUp = true
}

/// A YouTube video. Until it's played, it's only a picture, which turns over and flies off along with the card.
struct VideoView: View {
    let video: Video
    let palette: CardPalette
    /// False while the card is being written on, when a click selects it.
    let canPlay: Bool

    @Environment(\.youTube) private var youTube
    @Environment(\.isFaceUp) private var isFaceUp
    @Environment(\.openURL) private var openURL
    @State private var poster: CGImage?
    @State private var details: YouTube.Details?
    @State private var isPlaying = false
    @State private var isHovered = false

    private static let footer: CGFloat = 36
    private static let shape = RoundedRectangle(cornerRadius: Radius.field)

    private var shownDetails: YouTube.Details? { details ?? youTube?.cachedDetails(of: video) }

    var body: some View {
        VStack(spacing: 0) {
            Color.black
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    if isPlaying { VideoPlayer(video: video) } else { cover }
                }
                .clipped()
            info
        }
        .background(palette.inset)
        .clipShape(Self.shape)
        .overlay(Self.shape.strokeBorder(palette.border).allowsHitTesting(false))
        .contentShape(Self.shape)
        .staysPut()
        .task(id: video.id) {
            poster = await youTube?.poster(of: video)
            details = await youTube?.details(of: video)
        }
        .onChange(of: isFaceUp) { if !isFaceUp { isPlaying = false } }
        .onChange(of: canPlay) { if !canPlay { isPlaying = false } }
    }

    private var cover: some View {
        Button { isPlaying = true } label: {
            Color.clear
                .overlay {
                    if let image = poster ?? youTube?.cachedPoster(of: video) {
                        // The smaller picture has black bars, which this crops off.
                        Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill()
                    }
                }
                .clipped()
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 44)
                        .background(isHovered && canPlay ? Self.red : .black.opacity(0.6), in: .rect(cornerRadius: Radius.field))
                        .animation(Motion.state, value: isHovered)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel("Play video\(shownDetails.map { ", \($0.title)" } ?? "")")
    }

    private static let red = RGB(0xE62117).color()

    private var info: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "play.rectangle.fill").foregroundStyle(Self.red).accessibilityHidden(true)
            // Not over the picture, which often has words of its own there.
            if let shownDetails {
                HStack(spacing: 0) {
                    Text(shownDetails.title).foregroundStyle(palette.ink)
                    // A long title is cut short before the channel is.
                    Text(" — \(shownDetails.channel)").layoutPriority(1)
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            } else {
                Text("YouTube")
            }
            Spacer(minLength: 0)
            Button { openURL(video.link) } label: {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 24, height: 24)
                    .lightsUp(in: .circle, palette.hoverLight)
            }
            .buttonStyle(.plain)
            .help("Open on YouTube")
            .accessibilityLabel("Open on YouTube")
        }
        .textStyle(.labelSmall)
        .foregroundStyle(palette.muted)
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: Self.footer)
    }
}

/// YouTube's own player, which starts at once.
private struct VideoPlayer: NSViewRepresentable {
    let video: Video

    /// YouTube only plays on a page that says where it is. This one is nowhere.
    private static let page = URL(string: "https://flashcards.local")!

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let settings = WKWebViewConfiguration()
        settings.mediaTypesRequiringUserActionForPlayback = []
        settings.preferences.isElementFullscreenEnabled = true
        let view = WKWebView(frame: .zero, configuration: settings)
        view.underPageBackgroundColor = .black
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.loadHTMLString(Self.html(video), baseURL: Self.page)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    /// Otherwise it could be heard for a while after it's gone.
    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        view.pauseAllMediaPlayback()
        view.loadHTMLString("", baseURL: nil)
    }

    private static func html(_ video: Video) -> String {
        """
        <!DOCTYPE html>
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html, body { margin: 0; height: 100%; background: #000; overflow: hidden } iframe { border: 0; width: 100%; height: 100% }</style>
        <iframe src="https://www.youtube-nocookie.com/embed/\(video.id)?autoplay=1&rel=0&start=\(video.start ?? 0)"
            referrerpolicy="strict-origin-when-cross-origin"
            allow="autoplay; encrypted-media; fullscreen; picture-in-picture" allowfullscreen></iframe>
        """
    }

    /// Links in the player open in the browser.
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType == .linkActivated, action.targetFrame?.isMainFrame != false else { return .allow }
            open(action)
            return .cancel
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            open(action)
            return nil
        }

        private func open(_ action: WKNavigationAction) {
            if let url = action.request.url, ["http", "https"].contains(url.scheme) { NSWorkspace.shared.open(url) }
        }
    }
}
