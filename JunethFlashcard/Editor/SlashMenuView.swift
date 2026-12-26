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

    private static let width: CGFloat = 245
    private static let row: CGFloat = 32
    private static let visibleRows = 8
    private static let padding: CGFloat = 6
    /// The clear glass that shows around the sheet the commands are on.
    static let rim: CGFloat = 4
    private static let gap: CGFloat = 6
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

    private static func height(_ rows: Int) -> CGFloat {
        // Half a row more shows there is something to scroll to.
        let shown = rows > visibleRows ? CGFloat(visibleRows) + 0.5 : CGFloat(rows)
        return shown * row + 2 * (padding + rim)
    }

    var body: some View {
        let line = Self.line(menu, editor)
        let left = max(Self.margin, min(line.minX - Self.margin, window.width - Self.width - Self.margin))
        // The edge nearest the line, which stays still as the menu's height changes.
        let edge = isAbove ? line.minY - Self.gap : line.maxY + Self.gap
        rows
            // Only the glass around the commands springs. If they slid to their new places, they'd cross over each
            // other and the ones just added. Grouped, they still move as one with the top of a menu above its line.
            .transaction { $0.animation = nil }
            .geometryGroup()
            .menuGlass(palette, width: Self.width, height: Self.height(menu.commands.count))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Commands")
            .animation(PageEditor.spring, value: menu.commands)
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
        guard !isPlain else { return .opacity.animation(Self.fade) }
        // A transition is for the whole view, which is as big as the window, so the point is a place in that.
        let anchor = UnitPoint(x: point.x / max(window.width, 1), y: point.y / max(window.height, 1))
        let scale = AnyTransition.scale(scale: Self.smallest, anchor: anchor)
        return .asymmetric(
            insertion: scale.animation(Self.spring).combined(with: .opacity.animation(Self.fade)),
            removal: scale.combined(with: .opacity).animation(Self.fade)
        )
    }

    private var rows: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(menu.commands.enumerated()), id: \.element) { index, command in
                        row(command, isSelected: index == menu.selected)
                            .onContinuousHover { phase in
                                // Only a pointer that moves takes over from the arrow keys.
                                if case .active = phase { editor.highlight(index) }
                            }
                            .transition(.identity)
                    }
                }
                .padding(Self.padding)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: menu.selected) { _, selected in
                if menu.commands.indices.contains(selected) { scroll.scrollTo(menu.commands[selected]) }
            }
        }
    }

    private func row(_ command: EditorCommand, isSelected: Bool) -> some View {
        Button { editor.choose(command) } label: {
            HStack(spacing: Spacing.sm) {
                Group {
                    if let weight = command.weight {
                        SeparatorLine(weight: weight, dotGap: 3).frame(width: 18)
                    } else {
                        Image(systemName: command.symbol).font(.system(size: 13, weight: .medium))
                    }
                }
                    .foregroundStyle(palette.card.muted)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(command.name).textStyle(command.style).foregroundStyle(palette.card.ink).italic(command == .italic)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Spacing.sm)
            .frame(height: Self.row)
            .background(isSelected ? palette.hoverLight : .clear, in: .rect(cornerRadius: Radius.tile - Self.padding))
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
