import SwiftUI

/// One side of a card, to read or to write on. Both are set and drawn the same way, so nothing moves as
/// writing starts or ends.
struct PageView: View {
    let blocks: [Block]
    /// `nil` when the page is only being read.
    var editor: PageEditor?
    let palette: CardPalette
    let face: Typeface
    /// Shown faintly in an empty title.
    let prompt: String
    /// What changed, when an old version is shown.
    var marks: [Block.ID: BlockMark] = [:]

    var body: some View {
        let metrics = PageMetrics(blocks)
        let drag = editor?.drag
        let lifted = drag.flatMap { drag in blocks.firstIndex { $0.id == drag.ids[0] }.map { $0..<$0 + drag.ids.count } }
        let selected = editor.flatMap { editor in drag == nil ? editor.page.selectedBlocks : lifted.flatMap { $0.count > 1 ? $0 : nil } }
        PageLayout(metrics: metrics, lifted: lifted, liftedTop: editor?.liftedTop ?? 0, visible: editor?.visible) {
            ForEach(metrics.groups) { group in
                decoration(group)
                    .accessibilityHidden(true)
                    .layoutValue(key: PageLayout.Slot.self, value: .group(group.blocks))
            }
            if let selected {
                SelectionPlate(palette: palette, isLifted: lifted != nil)
                    .keepsUp(isLifted: lifted != nil)
                    .accessibilityHidden(true)
                    .layoutValue(key: PageLayout.Slot.self, value: .group(selected))
                    .transition(.identity)
            } else if let editor, let index = blocks.firstIndex(where: { $0.id == editor.page.focus }) {
                BlockPlate(block: blocks[index], color: palette.shaded(PageStyle.caretShade).color(), ink: palette.ink)
                    .keepsUp(isLifted: lifted?.contains(index) == true)
                    .accessibilityHidden(true)
                    .layoutValue(key: PageLayout.Slot.self, value: .block(index, isPlate: true))
                    // Changes line at once, as the caret does.
                    .id(editor.page.focus)
                    .transition(.identity)
            }
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                BlockView(
                    block: block,
                    place: metrics.places[index],
                    editor: editor,
                    palette: palette,
                    face: face,
                    prompt: index == 0 && block.text.isEmpty ? prompt : nil,
                    mark: marks[block.id],
                    isQuiet: selected != nil
                )
                .background {
                    if lifted == index..<index + 1 {
                        BlockPlate(block: block, color: palette.shaded(PageStyle.caretShade).color(), ink: palette.ink)
                            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let editor, index > 0 || lifted?.contains(index) == true {
                        BlockHandle(id: block.id, editor: editor, palette: palette)
                            .offset(x: -Self.margin.width + 6, y: firstLine(block) - BlockHandle.size.height / 2)
                    }
                }
                .keepsUp(isLifted: lifted?.contains(index) == true)
                .layoutValue(key: PageLayout.Slot.self, value: .block(index))
                .zIndex(lifted?.contains(index) == true ? 1 : 0)
                .transition(.identity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { editor?.top = $0 }
        .background {
            if let editor {
                GeometryReader { page in
                    // A scroll view keeps clicks under a short page to itself. As a background, this reaches down
                    // to them without making the page any taller.
                    ClickCatcher(editor: editor)
                        .frame(
                            width: page.size.width + 2 * Self.margin.width,
                            height: max(page.size.height, editor.viewport.height) + 2 * Self.margin.height
                        )
                        .offset(x: -Self.margin.width, y: -Self.margin.height)
                }
            }
        }
    }

    /// Room around a page that's being written on, for what goes beside and behind its blocks.
    static let margin = CGSize(width: Spacing.card, height: Spacing.sm)

    /// From the top of a block to the middle of its first line.
    private func firstLine(_ block: Block) -> CGFloat {
        switch block.kind {
        case .separator: SeparatorLine.height / 2
        case .code: PageStyle.codePadding + PageStyle.code.lineHeight / 2
        case .equation: max(EquationArt.leastHeight, EquationArt.block(block.text.string, ink: palette.font)?.height ?? 0) / 2
        case .image, .video: BlockHandle.size.height / 2
        default: PageStyle.text(block.kind).lineHeight / 2
        }
    }

    @ViewBuilder
    private func decoration(_ group: PageMetrics.Group) -> some View {
        switch group.id.decoration {
        case .focus:
            Capsule()
                .fill(palette.ink)
                .frame(width: PageStyle.focusWidth)
                .padding(.vertical, -PageStyle.focusReach)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .block:
            RoundedRectangle(cornerRadius: Radius.field)
                .fill(palette.inset)
                .padding(.vertical, -PageStyle.blockEnds)
        }
    }
}

/// Behind blocks that are selected together, in one piece. In the hand, it's solid, as they pass over others.
private struct SelectionPlate: View {
    let palette: CardPalette
    let isLifted: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: Radius.field - Spacing.xs)
            .fill(isLifted ? palette.shaded(PageStyle.caretShade).color() : .clear)
            .shadow(color: .black.opacity(isLifted ? 0.25 : 0), radius: 10, y: 4)
            .overlay(RoundedRectangle(cornerRadius: Radius.field - Spacing.xs).fill(palette.ink.opacity(isLifted ? 0 : 0.14)))
            .padding(.horizontal, -10)
            .padding(.vertical, -Spacing.xs)
    }
}

/// Behind a whole block, reaching a little way out of it.
private struct BlockPlate: View {
    let block: Block
    let color: Color
    let ink: Color

    var body: some View {
        switch (block.kind, block.decoration) {
        case (.code, _): RoundedRectangle(cornerRadius: Radius.field).fill(color)
        case (.image, _), (.video, _):
            // Beside an image that doesn't fill the page, or else only a rim around it.
            RoundedRectangle(cornerRadius: Radius.field + Spacing.xs)
                .fill(color)
                .strokeBorder(ink.opacity(0.35), lineWidth: 1.5)
                .padding(-Spacing.xs)
        case (.equation, _): RoundedRectangle(cornerRadius: Radius.field).fill(color).padding(.horizontal, -10).padding(.vertical, -10)
        case (_, .block): RoundedRectangle(cornerRadius: Radius.field - Spacing.xs).fill(color).padding(.horizontal, Spacing.xs).padding(.vertical, -Spacing.xs)
        case (.separator, _): RoundedRectangle(cornerRadius: Radius.field - Spacing.xs).fill(color).padding(.horizontal, -10).padding(.vertical, -SeparatorLine.reach)
        default: RoundedRectangle(cornerRadius: Radius.field - Spacing.xs).fill(color).padding(.horizontal, -10).padding(.vertical, -Spacing.xs)
        }
    }
}

private extension View {
    /// A block in the hand is always right under the pointer, even as the others slide out of its way.
    func keepsUp(isLifted: Bool) -> some View {
        geometryGroup().transaction { if isLifted { $0.animation = nil } }
    }
}

/// Stacks the blocks, and stretches each decoration behind the blocks it goes with.
private struct PageLayout: Layout {
    enum Slot: LayoutValueKey {
        /// The plate goes behind the block.
        case block(Int, isPlate: Bool = false)
        case group(Range<Int>)

        static let defaultValue: Slot? = nil
    }

    let metrics: PageMetrics
    /// The blocks in the hand, and where the top of the first is on the page. Their place is kept free for them.
    let lifted: Range<Int>?
    let liftedTop: CGFloat
    /// The part of a page too tall for the card that's in sight.
    let visible: ClosedRange<CGFloat>?

    /// The top and bottom of each block.
    private func rows(_ subviews: Subviews, width: CGFloat?) -> [ClosedRange<CGFloat>] {
        var heights = [CGFloat](repeating: 0, count: metrics.places.count)
        for subview in subviews {
            guard case .block(let index, isPlate: false) = subview[Slot.self] else { continue }
            heights[index] = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        return metrics.rows(heights)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 504, height: 0)).width
        let rows = rows(subviews, width: width)
        return CGSize(width: width, height: (rows.last?.upperBound ?? 0) + metrics.below)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var rows = rows(subviews, width: bounds.width)
        let slots = rows
        if let lifted, rows.indices.contains(lifted.upperBound - 1) {
            let first = rows[lifted.lowerBound].lowerBound, height = rows[lifted.upperBound - 1].upperBound - first
            // It can only just leave the page, or the part of it that's in sight.
            let lowest = min(bounds.height, visible?.upperBound ?? .infinity) - height + Spacing.xs
            let top = max(max(0, visible?.lowerBound ?? 0) - Spacing.xs, min(liftedTop, lowest))
            for index in lifted { rows[index] = rows[index].lowerBound - first + top...rows[index].upperBound - first + top }
        }
        for subview in subviews {
            let row: ClosedRange<CGFloat>? = switch subview[Slot.self] {
            case .block(let index, _): rows[index]
            // A bar or box of their own goes along with the blocks. One they share stays where it is.
            case .group(let blocks) where lifted?.contains(blocks) == true: rows[blocks.lowerBound].lowerBound...rows[blocks.upperBound - 1].upperBound
            case .group(let blocks): slots[blocks.lowerBound].lowerBound...slots[blocks.upperBound - 1].upperBound
            case nil: nil
            }
            guard let row else { continue }
            subview.place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + row.lowerBound),
                proposal: ProposedViewSize(width: bounds.width, height: row.upperBound - row.lowerBound)
            )
        }
    }
}

private struct BlockView: View {
    let block: Block
    let place: PageMetrics.Place
    let editor: PageEditor?
    let palette: CardPalette
    let face: Typeface
    let prompt: String?
    let mark: BlockMark?
    let isQuiet: Bool

    @Environment(\.enlarger) private var enlarger
    @State private var codeWidth: CGFloat = 0
    /// Where an image is on the card, in global coordinates.
    @State private var pictureFrame = CGRect.zero

    /// Fills the page's width. The page takes the clicks on it, along with those near it.
    private func separator(_ weight: Block.Weight) -> some View {
        SeparatorLine(weight: weight)
            .foregroundStyle(palette.ink)
            .opacity(mark == .removed ? 0.3 : 1)
            // It has no words to mark.
            .background {
                if let mark, mark != .removed {
                    RoundedRectangle(cornerRadius: 2).fill(palette.wash.color()).padding(.vertical, -Spacing.xs)
                }
            }
            .overlay(alignment: .leading) {
                if let editor {
                    BlockTextEditor(block: block, editor: editor, look: look, isQuiet: isQuiet, prompt: prompt, label: block.spokenKind).frame(width: 0, height: 0)
                }
            }
            .allowsHitTesting(false)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { editor?.frames[block.id] = $0 }
            .accessibilityElement()
            .accessibilityLabel(block.spokenKind)
            .accessibilityAddTraits(.isStaticText)
            .selectable(block.id, editor)
    }

    /// An image or a video. While the page is written on, a click selects it. Otherwise it enlarges the image or plays
    /// the video.
    @ViewBuilder
    private var media: some View {
        let content = Group {
            if let picture = block.picture {
                PictureFrame(picture: picture) { self.picture(picture) }
            } else if let video = block.video {
                VideoView(video: video, palette: palette, canPlay: editor == nil).allowsHitTesting(editor == nil)
            }
        }
        .opacity(mark == .removed ? 0.3 : 1)
        .background {
            if let mark, mark != .removed {
                RoundedRectangle(cornerRadius: Radius.field + Spacing.xs).fill(palette.wash.color()).padding(-Spacing.xs)
            }
        }
        if let editor {
            content
                .contentShape(.rect)
                .selectsBlocks(editor) { _ in editor.selectWhole(block.id) }
                .contextMenu { choices(editor) }
                .overlay(alignment: .top) {
                    BlockTextEditor(block: block, editor: editor, look: look, isQuiet: isQuiet, label: block.spokenKind).frame(width: 0, height: 0)
                }
                .accessibilityElement()
                .accessibilityLabel(block.spokenKind)
                .accessibilityAddTraits(.isImage)
                .selectable(block.id, editor)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { editor.frames[block.id] = $0 }
        } else {
            content
        }
    }

    @ViewBuilder
    private func picture(_ picture: Picture) -> some View {
        let view = PictureView(picture: picture, palette: palette)
        if editor == nil, let enlarger {
            view
                .opacity(enlarger.current == block.id ? 0 : 1)
                .contentShape(PictureView.shape)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pictureFrame = $0 }
                .onTapGesture { enlarger.open(block.id, picture, pictureFrame) }
                .pointerStyle(.zoomIn)
                .accessibilityElement()
                .accessibilityLabel(block.spokenKind)
                .accessibilityAddTraits([.isImage, .isButton])
                .accessibilityAction { enlarger.open(block.id, picture, pictureFrame) }
        } else {
            view.accessibilityElement().accessibilityLabel(block.spokenKind).accessibilityAddTraits(.isImage)
        }
    }

    @ViewBuilder
    private func choices(_ editor: PageEditor) -> some View {
        if let size = block.picture?.size {
            Picker("Size", selection: Binding { size } set: { editor.resize(block.id, to: $0) }) {
                ForEach(Picture.Size.allCases) { Text($0.name) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        Button(block.kind == .image ? "Copy image" : "Copy link", systemImage: "doc.on.doc") {
            editor.selectWhole(block.id)
            editor.copyBlock()
        }
        Button("Delete", systemImage: "trash", role: .destructive) { editor.remove(block.id) }
    }

    private var style: TextStyle { PageStyle.style(block.kind, face) }

    private var look: TextLook {
        TextLook(style: style, ink: palette.font, pill: palette.pill, wash: palette.wash, faded: palette.faded, wraps: block.kind != .code)
    }

    var body: some View {
        if block.kind == .separator {
            separator(block.weight ?? .regular).transition(.identity)
        } else if block.kind.isMedia {
            media.transition(.identity)
        } else if block.kind == .code {
            code.transition(.identity)
        } else if block.kind == .equation {
            equation.transition(.identity)
        } else {
            text(look, leading: place.leading, trailing: place.trailing)
                .overlay(alignment: .topLeading) {
                    if let prompt {
                        BlockText(text: RichText(prompt), look: look, leading: place.leading)
                            .opacity(0.4)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .transition(.identity)
                    }
                    if block.kind == .bullet { bullet.transition(.identity) }
                }
                .transition(.identity)
        }
    }

    @ViewBuilder
    private func text(_ look: TextLook, leading: CGFloat = 0, trailing: CGFloat = 0) -> some View {
        if let editor {
            BlockTextEditor(block: block, editor: editor, look: look, leading: leading, trailing: trailing, isQuiet: isQuiet, prompt: prompt, label: block.spokenKind)
                .pointerStyle(.horizontalText)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { editor.frames[block.id] = $0 }
        } else {
            BlockText(text: block.text, look: look, leading: leading, trailing: trailing)
                .accessibilityElement()
                .accessibilityLabel(block.spoken)
                .accessibilityAddTraits(block.kind.isHeading ? .isHeader : .isStaticText)
                .accessibilityHeading(headingLevel)
                .accessibilityHidden(block.text.isBlank)
        }
    }

    private var headingLevel: AccessibilityHeadingLevel {
        switch block.kind {
        case .title: .h1
        case .subtitle: .h2
        case .heading: .h3
        case .strong: .h4
        default: .unspecified
        }
    }

    /// Level with the middle of the first line's small letters.
    private var bullet: some View {
        let font = style.nsFont
        let size = PageStyle.bulletDot
        return Group {
            if block.level == 1 {
                Circle().strokeBorder(palette.ink, lineWidth: 1.25)
            } else {
                Circle().fill(palette.ink)
            }
        }
        .opacity(mark == .removed ? 0.5 : 1)
        .frame(width: size, height: size)
        .offset(x: place.leading - PageStyle.bulletIndent / 2 - size / 2 - 1, y: look.baseline - (font.xHeight + size) / 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Its LaTeX is always there while the page is written on, to take the caret, but only shows once it has it.
    private var equation: some View {
        let latex = block.text.string, isOpen = editor?.openSource == block.id
        return EquationBlock(id: block.id, latex: latex, palette: palette, isOpen: isOpen, editor: editor, select: { editor?.openSource(of: block.id) }) {
            if let editor {
                BlockTextEditor(block: block, editor: editor, look: look, isQuiet: isQuiet, label: "LaTeX")
                    .pointerStyle(.horizontalText)
                    .overlay(alignment: .topLeading) {
                        if latex.isEmpty {
                            BlockText(text: RichText("LaTeX"), look: look).opacity(0.4).allowsHitTesting(false).accessibilityHidden(true).transition(.identity)
                        }
                    }
                    .padding(.trailing, 24)
                    .overlay(alignment: .topTrailing) { LatexWarning(latex: latex, color: palette.muted).frame(height: look.style.lineHeight) }
                    .padding(.horizontal, PageStyle.sourceSides)
                    .padding(.vertical, PageStyle.sourceEnds)
                    .background(palette.inset, in: .rect(cornerRadius: Radius.field))
                    .overlay(RoundedRectangle(cornerRadius: Radius.field).strokeBorder(palette.border).allowsHitTesting(false))
                    .padding(.top, PageStyle.sourceGap)
                    .frame(height: isOpen ? nil : 0, alignment: .top)
                    .opacity(isOpen ? 1 : 0)
                    .allowsHitTesting(isOpen)
            }
        }
        .opacity(mark == .removed ? 0.35 : 1)
        .background {
            if let mark, mark != .removed {
                RoundedRectangle(cornerRadius: Radius.field).fill(palette.wash.color()).padding(.vertical, -Spacing.xs)
            }
        }
        .padding(.leading, place.leading)
        .padding(.trailing, place.trailing)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { editor?.frames[block.id] = $0 }
    }

    private var code: some View {
        ScrollView(.horizontal) {
            // A click past the end of a line still lands in the code.
            text(look).frame(minWidth: codeWidth, alignment: .leading)
        }
        .scrollIndicators(.never)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { codeWidth = $0 }
        .padding(PageStyle.codePadding)
        .overlay(RoundedRectangle(cornerRadius: Radius.field).strokeBorder(palette.border).allowsHitTesting(false))
    }
}

extension View {
    /// Lets VoiceOver select a block that isn't text itself, as a click does, and do what can be done with it.
    @ViewBuilder
    func selectable(_ id: Block.ID, _ editor: PageEditor?, select: (() -> Void)? = nil) -> some View {
        if let editor {
            accessibilityAction { if let select { select() } else { editor.selectWhole(id) } }
                .accessibilityActions {
                    // They're listed the other way round.
                    ForEach(editor.actions(for: id).reversed()) { action in Button(action.name, action: action.run) }
                }
        } else {
            self
        }
    }
}

/// A line across the page, in the current foreground style. Its shapes are Craft's.
struct SeparatorLine: View {
    let weight: Block.Weight
    /// Between the dots of the lightest one.
    var dotGap: CGFloat = 10

    /// The same for every weight, so that changing it moves nothing.
    static let height: CGFloat = 4
    /// How far past it a click still selects it, and its background goes.
    static let reach: CGFloat = 10

    var body: some View {
        Group {
            switch weight {
            case .extraLight:
                HStack(spacing: dotGap) {
                    ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 3, height: 3) }
                }
            case .light:
                HorizontalLine().stroke(style: StrokeStyle(lineWidth: 1, dash: [1.5, 3.5])).frame(height: 1)
            case .regular: Capsule().frame(height: 1)
            case .heavy: Capsule().frame(height: 2)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
    }
}

private nonisolated struct HorizontalLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path {
            $0.move(to: CGPoint(x: rect.minX, y: rect.midY))
            $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// A block's text, only to be read.
struct BlockText: View {
    let text: RichText
    let look: TextLook
    var leading: CGFloat = 0
    var trailing: CGFloat = 0

    /// Letters can reach a little way out of their line.
    private static let overhang: CGFloat = 8

    var body: some View {
        let width = leading + trailing
        TypesetLayout(size: { Self.size(text, look, width, $0) }) {
            Canvas { context, size in
                let typeset = Typeset.text(text, look, width: size.width - 2 * Self.overhang - width)
                context.withCGContext { typeset.draw(at: CGPoint(x: Self.overhang + leading, y: Self.overhang), in: $0) }
            }
            .padding(-Self.overhang)
        }
    }

    /// Fills the width on offer, or takes what it needs when there is none.
    static func size(_ text: RichText, _ look: TextLook, _ insets: CGFloat, _ proposal: ProposedViewSize) -> CGSize {
        let offered = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let size = Typeset.text(text, look, width: (offered ?? BlockTextView.unlimited.width) - insets).size
        // The caret goes after the last letter.
        let needed = size.width + insets + 2
        return CGSize(width: look.wraps ? offered ?? needed : max(needed, offered ?? 0), height: size.height)
    }
}

private struct TypesetLayout: Layout {
    let size: (ProposedViewSize) -> CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { size(proposal) }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews { subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}
