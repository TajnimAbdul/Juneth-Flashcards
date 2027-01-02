import SwiftUI

/// A message in the chat, with a row under it for what can be done with it. Most of that only shows under the pointer, but its
/// room is always there, so that nothing moves.
struct MessageFrame<Content: View, Actions: View>: View {
    var alignment = HorizontalAlignment.leading
    @ViewBuilder let content: Content
    /// What's in the row. It's told whether the pointer is on the message.
    @ViewBuilder let actions: (Bool) -> Actions

    /// Here and not in the chat, so that only this message is drawn again.
    @State private var isHovered = false
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    var body: some View {
        VStack(alignment: alignment, spacing: MessageRow.gap) {
            VStack(alignment: alignment, spacing: Spacing.md) { content }
            // With VoiceOver, there's no pointer to bring them out.
            HStack(spacing: 2) { actions(isHovered || isVoiceOverOn) }
                .frame(height: MessageRow.height)
                .padding(.horizontal, -MessageRow.inset)
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .padding(.bottom, -MessageRow.overlap)
        .animation(Motion.state, value: isHovered)
    }
}

enum MessageRow {
    static let height: CGFloat = 24
    /// Between the message and its row.
    static let gap: CGFloat = 6
    /// How much of the space to the next message it takes.
    static let overlap: CGFloat = 8
    /// The room around an icon, which sticks out so that the icon itself is in line with the text.
    static let inset: CGFloat = 6
    /// What an answer that's being written needs under it, or it would move up as its row comes.
    static let room = gap + height - overlap - Spacing.md
}

/// One of the buttons under a message.
struct MessageButton: View {
    let symbol: String
    let name: String
    let look: ChatLook
    var isMirrored = false
    var isOn = false
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .scaleEffect(x: isMirrored ? -1 : 1)
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(look.muted)
                .frame(width: 26, height: MessageRow.height)
                .lightsUp(in: shape, look.hoverLight)
                .background(isOn ? look.field : .clear, in: shape)
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }
}

/// Copies a message, and says so for a moment.
struct CopyButton: View {
    let name: String
    let look: ChatLook
    let copy: () -> Void

    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        MessageButton(symbol: isCopied ? "checkmark" : "clipboard", name: isCopied ? "Copied" : name, look: look) {
            copy()
            withAnimation(Motion.state) { isCopied = true }
            copies += 1
            Announcement.post("Copied")
        }
        .task(id: copies) {
            guard isCopied, (try? await Task.sleep(for: .seconds(1.4))) != nil else { return }
            withAnimation(Motion.state) { isCopied = false }
        }
    }
}

/// When a message was sent.
struct MessageTime: View {
    let date: Date
    let look: ChatLook

    var body: some View {
        Text(date, format: .dateTime.hour().minute())
            .textStyle(.labelSmall.face(look.typeface))
            .monospacedDigit()
            .foregroundStyle(look.muted)
            .padding(.horizontal, 6)
            .help(date.formatted(date: .complete, time: .shortened))
    }
}

extension View {
    /// Out of sight and out of reach until it's shown, while it keeps its room.
    func comesOut(_ isShown: Bool) -> some View {
        opacity(isShown ? 1 : 0).allowsHitTesting(isShown).accessibilityHidden(!isShown)
    }
}
