import SwiftUI

/// The `/` menu, beside the line it was opened on. Takes up the whole window, to place the menu anywhere in it.
struct SlashMenuView: View {
    let menu: SlashMenu
    let editor: PageEditor
    let palette: StudyPalette
    let window: CGSize

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Kept while it's open, so it doesn't jump over the line as it gets shorter.
    @State private var isAbove: Bool

    static let width: CGFloat = 245
    static let row: CGFloat = 32
    static let visibleRows = 8
    static let padding: CGFloat = 6
    /// The clear glass that shows around the sheet the commands are on.
    static let rim: CGFloat = 4
    static let gap: CGFloat = 6
    private static let margin: CGFloat = 12

    // Measured in Craft. It opens from a little under its size, grows a little too big, then springs back.
    private static let smallest: CGFloat = 0.95
    private static let spring = Animation.spring(duration: 0.25, bounce: 0.5)
    private static let fade = Animation.easeInOut(duration: 0.1)

    init(menu: SlashMenu, editor: PageEditor, palette: StudyPalette, window: CGSize) {
        self.menu = menu
        self.editor = editor
        self.palette = palette
        self.window = window
        let line = Self.line(menu, editor)
        let room = window.height - Self.margin - line.maxY - Self.gap
        _isAbove = State(initialValue: room < Self.height(menu.commands.count) && line.minY > window.height - line.maxY)
    }

    /// The `/`, in global coordinates.
    private static func line(_ menu: SlashMenu, _ editor: PageEditor) -> CGRect {
        let block = editor.frames[editor.page.focus] ?? .zero
        return menu.anchor.offsetBy(dx: block.minX, dy: block.minY)
    }

    static func height(_ rows: Int, of visibleRows: Int = visibleRows) -> CGFloat {
        // Half a row more shows there is something to scroll to.
        let shown = rows > visibleRows ? CGFloat(visibleRows) + 0.5 : CGFloat(rows)
        return shown * row + 2 * (padding + rim)
    }

    var body: some View {
        let line = Self.line(menu, editor)
        let left = max(Self.margin, min(line.minX - Self.margin, window.width - Self.width - Self.margin))
        // The edge nearest the line, which stays still as the menu's height changes.
        let edge = isAbove ? line.minY - Self.gap : line.maxY + Self.gap
        SlashMenuSheet(commands: menu.commands, selected: menu.selected, palette: palette, highlight: editor.highlight, choose: editor.choose) { command in
            if let weight = command.weight {
                SeparatorLine(weight: weight, dotGap: 3).frame(width: 18)
            } else {
                Image(systemName: command.symbol)
            }
        } name: { command in
            Text(command.name).textStyle(command.style).foregroundStyle(palette.card.ink).italic(command == .italic)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            // It still reports while it fades out.
            if editor.menu != nil { editor.menuFrame = frame }
        }
        .onClickOutside(ignoring: []) { editor.closeMenu() }
        .transition(Self.transition(from: CGPoint(x: left + Self.width / 2, y: edge), in: window, isPlain: reduceMotion))
        .padding(.leading, left)
        .padding(.top, isAbove ? 0 : edge)
        .padding(.bottom, isAbove ? window.height - edge : 0)
        .frame(width: window.width, height: window.height, alignment: isAbove ? .bottomLeading : .topLeading)
    }

    /// Springs out of the middle of its edge nearest the line, and shrinks back into it.
    static func transition(from point: CGPoint, in window: CGSize, isPlain: Bool) -> AnyTransition {
        // A transition is for the whole view, which is as big as the window, so the point is a place in that.
        transition(from: UnitPoint(x: point.x / max(window.width, 1), y: point.y / max(window.height, 1)), isPlain: isPlain)
    }

    static func transition(from anchor: UnitPoint, isPlain: Bool) -> AnyTransition {
        guard !isPlain else { return .opacity.animation(Self.fade) }
        let scale = AnyTransition.scale(scale: Self.smallest, anchor: anchor)
        return .asymmetric(
            insertion: scale.animation(Self.spring).combined(with: .opacity.animation(Self.fade)),
            removal: scale.combined(with: .opacity).animation(Self.fade)
        )
    }
}

/// The menu's glass with the commands on it. The tutor's box to write in has one too.
struct SlashMenuSheet<Command: Hashable, Icon: View, Name: View>: View {
    let commands: [Command]
    let selected: Int
    let palette: StudyPalette
    let highlight: (Int) -> Void
    let choose: (Command) -> Void
    /// With more, it scrolls.
    var visibleRows = SlashMenuView.visibleRows
    @ViewBuilder let icon: (Command) -> Icon
    @ViewBuilder let name: (Command) -> Name

    var body: some View {
        rows
            // Only the glass around the commands springs. If they slid to their new places, they'd cross over each
            // other and the ones just added. Grouped, they still move as one with the top of a menu above its line.
            .transaction { $0.animation = nil }
            .geometryGroup()
            .menuGlass(palette, width: SlashMenuView.width, height: SlashMenuView.height(commands.count, of: visibleRows))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Commands")
            .animation(PageEditor.spring, value: commands)
    }

    private var rows: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(commands.enumerated()), id: \.element) { index, command in
                        row(command, isSelected: index == selected)
                            .onContinuousHover { phase in
                                // Only a pointer that moves takes over from the arrow keys.
                                if case .active = phase { highlight(index) }
                            }
                            .transition(.identity)
                    }
                }
                .padding(SlashMenuView.padding)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: selected) { _, selected in
                if commands.indices.contains(selected) { scroll.scrollTo(commands[selected]) }
            }
        }
    }

    private func row(_ command: Command, isSelected: Bool) -> some View {
        Button { choose(command) } label: {
            HStack(spacing: Spacing.sm) {
                icon(command)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.card.muted)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                name(command)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Spacing.sm)
            .frame(height: SlashMenuView.row)
            .background(isSelected ? palette.hoverLight : .clear, in: .rect(cornerRadius: Radius.tile - SlashMenuView.padding))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension View {
    /// A sheet of frosted glass in the card's colour, in a ring of clear glass.
    func menuGlass(_ palette: StudyPalette, width: CGFloat, height: CGFloat? = nil) -> some View {
        let sheet = RoundedRectangle(cornerRadius: Radius.tile)
        let glass = RoundedRectangle(cornerRadius: Radius.tile + SlashMenuView.rim)
        return clipShape(sheet)
            .background(palette.menuSheet, in: sheet)
            .overlay(sheet.strokeBorder(palette.menuEdge, lineWidth: 0.5))
            // A tint can't make glass solid enough to keep the card's colour outside the card.
            .glassEffect(.regular, in: sheet)
            .padding(SlashMenuView.rim)
            .frame(width: width, height: height, alignment: .top)
            .contentShape(glass)
            .glassEffect(.clear, in: glass)
            .environment(\.colorScheme, palette.sheetScheme)
    }
}

private extension EditorCommand {
    /// Text styles are shown in their own weight.
    var style: TextStyle {
        var style = TextStyle(face: .system, size: 14, weight: .regular, lineHeight: 20)
        switch self {
        case .title, .subtitle, .bold: style.weight = .bold
        case .heading, .strong: style.weight = .semibold
        case .inlineCode: style.face = .mono
        default: break
        }
        return style
    }
}
