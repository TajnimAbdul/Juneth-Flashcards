import SwiftUI
import WebKit

/// Where an answer that used Google Search got it from, and Google's own suggestions, which its terms ask for.
struct SourceList: View {
    let message: TutorChat.Message
    let look: ChatLook

    @State private var isOpen = false
    private static let shownAtFirst = 3

    var body: some View {
        let sources = isOpen ? message.sources : Array(message.sources.prefix(Self.shownAtFirst))
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(sources.enumerated()), id: \.offset) { _, source in
                Link(destination: source.url) {
                    HStack(spacing: 6) {
                        Image(systemName: "link").font(.system(size: 10, weight: .semibold))
                        Text(source.title).textStyle(.labelSmall.face(look.typeface)).lineLimit(1)
                    }
                    .foregroundStyle(look.muted)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .lightsUp(in: .capsule, look.hoverLight)
                    .background(look.field, in: .capsule)
                }
                .buttonStyle(.plain)
                .help(source.url.absoluteString)
            }
            if message.sources.count > Self.shownAtFirst, !isOpen {
                Button { isOpen = true } label: {
                    Text("\(message.sources.count - Self.shownAtFirst) more").textStyle(.labelSmall.face(look.typeface)).foregroundStyle(look.muted).padding(.horizontal, 8).frame(height: 22).lightsUp(in: .capsule, look.hoverLight)
                }
                .buttonStyle(.plain)
            }
            if let html = message.suggestions, !html.isEmpty {
                SearchSuggestions(html: html).frame(height: 48).clipShape(.rect(cornerRadius: 10))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sources")
    }
}

/// Shows Google's snippet as it came, without letting it run anything. A click on it opens the browser.
private struct SearchSuggestions: NSViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let settings = WKWebViewConfiguration()
        settings.defaultWebpagePreferences.allowsContentJavaScript = false
        settings.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: settings)
        view.navigationDelegate = context.coordinator
        // Google's own colours follow light and dark mode, but the page behind them doesn't.
        view.setValue(false, forKey: "drawsBackground")
        view.loadHTMLString("<meta name=\"color-scheme\" content=\"light dark\"><style>body{font:13px -apple-system}</style>\(html)", baseURL: nil)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType == .linkActivated else { return action.request.url?.absoluteString == "about:blank" ? .allow : .cancel }
            if let url = action.request.url, url.scheme == "https" { NSWorkspace.shared.open(url) }
            return .cancel
        }
    }
}

/// The cards the tutor would like to make, by topic. Nothing is made until the learner has answered.
struct PlanBox: View {
    let plan: [TutorChat.PlannedCards]
    let look: ChatLook
    /// `nil` once it's been answered.
    let agree: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("\(counted(plan.map(\.count).reduce(0, +), "card")) on \(counted(plan.count, "topic"))").textStyle(.labelLarge.face(look.typeface))
            VStack(spacing: 3) {
                ForEach(Array(plan.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
                        Text(item.topic).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Text("\(item.count)").monospacedDigit().foregroundStyle(look.muted)
                    }
                    .textStyle(.bodySmall.face(look.typeface))
                    .accessibilityElement(children: .combine)
                }
            }
            if let agree {
                HStack(spacing: Spacing.sm) {
                    Button(action: agree) { ChatCapsule(text: "Make them", look: look) }.buttonStyle(.plain)
                    Text("or write what to change").textStyle(.labelSmall.face(look.typeface)).foregroundStyle(look.muted)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(look.field, in: .rect(cornerRadius: Radius.field))
    }
}

/// Two cards that ask for the same thing. The learner decides whether to keep both.
struct DuplicateBox: View {
    let pair: Conversation.Pair
    let look: ChatLook
    /// `true` to delete the new one.
    let settle: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("These may be the same card").textStyle(.labelLarge.face(look.typeface))
            card("New" + (pair.decks.map { ", in “\($0.new)”" } ?? ""), pair.new)
            card("You had" + (pair.decks.map { ", in “\($0.old)”" } ?? ""), pair.old)
            HStack(spacing: Spacing.sm) {
                Button { settle(false) } label: { ChatCapsule(text: "Keep both", look: look) }
                Button { settle(true) } label: { ChatCapsule(text: "Delete the new one", look: look) }
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(look.field, in: .rect(cornerRadius: Radius.field))
    }

    /// The question and the answer, as their titles alone can be quite different.
    private func card(_ label: String, _ card: Card) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).textStyle(.labelSmall.face(look.typeface)).foregroundStyle(look.muted).lineLimit(1)
            lines(card.front).lineLimit(3)
            if !card.back.isBlank { lines(card.back).foregroundStyle(look.muted).lineLimit(2) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    /// The first line can be only a name, such as "Merge sort", with what it asks under it.
    private func lines(_ side: [Block]) -> some View {
        ForEach(Array(side.firstLines(2).enumerated()), id: \.offset) { CardTitle(text: $1, style: .bodySmall.face(look.typeface), width: 370, lines: 2) }
    }
}
