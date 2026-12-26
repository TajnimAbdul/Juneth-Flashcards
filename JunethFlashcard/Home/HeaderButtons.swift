import SwiftUI

/// The buttons at the end of the home screen's top bar. Each is a circle that opens into a capsule under the pointer,
/// to say what it does. Only one is open at a time.
///
/// They open to the left, and equally wide. So when the pointer goes from one to the other, the space one gives up is
/// what the other takes, and the pointer is still on it.
struct HeaderButtons: View {
    let createMenu: CreateMenu
    /// `nil` when there's nothing to resume.
    let resume: (() -> Void)?

    private enum Item: String, CaseIterable {
        case create = "Create…"
        case resume = "Resume study"

        /// How much wider the button is when it's open.
        var room: CGFloat { OpeningLabel.width(of: rawValue) }
    }

    /// Stays open while the pointer crosses the gap between them.
    @State private var opened: Item?

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Menu {
                createMenu
            } label: {
                label(.create, symbol: "plus")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Create")
            .onHover { if $0 { open(.create) } }

            if let resume {
                Button(action: resume) { label(.resume, symbol: "arrow.right") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Resume study")
                    .onHover { if $0 { open(.resume) } }
            }
        }
        .contentShape(.rect)
        .onHover { if !$0 { open(nil) } }
    }

    private func label(_ item: Item, symbol: String) -> some View {
        let room = resume == nil ? item.room : Item.allCases.map(\.room).max() ?? 0
        return OpeningLabel(title: item.rawValue, symbol: symbol, room: room, isOpen: opened == item)
    }

    private func open(_ item: Item?) {
        withAnimation(Motion.hover) { opened = item }
    }
}

/// An icon on a circle of glass, which widens into a capsule with a title beside it.
private struct OpeningLabel: View {
    let title: String
    let symbol: String
    /// For the title, and the space around it.
    let room: CGFloat
    let isOpen: Bool

    private static let style = TextStyle.labelLarge

    /// The room a title needs.
    static func width(of title: String) -> CGFloat {
        let text = NSAttributedString(string: title, attributes: [.font: style.nsFont, .tracking: style.tracking])
        return text.size().width.rounded(.up) + Spacing.md + Spacing.xs
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(title)
                .textStyle(Self.style)
                .fixedSize()
                // Comes in once there's room, and is gone before the room is. Only the fade has this timing, or the title
                // would move on its own too, instead of staying beside the icon.
                .animation(isOpen ? .easeOut(duration: 0.2).delay(0.08) : Motion.state) { $0.opacity(isOpen ? 1 : 0) }
                // The icon has space around it already, so there's less on that side.
                .padding(.leading, Spacing.md - Spacing.xs)
                .frame(width: room)
                // Always there, but cut off where the glass ends, so it can't be seen outside it or over the icon.
                .frame(width: isOpen ? room : 0, alignment: .trailing)
                .clipped()
                // Otherwise the menu is read out as two buttons.
                .accessibilityHidden(true)
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: TitleBar.controlHeight, height: TitleBar.controlHeight)
        }
        .foregroundStyle(Color.ink)
        .clipShape(.capsule)
        .glassCapsule()
    }
}
