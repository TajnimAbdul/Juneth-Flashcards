import SwiftUI

/// One side of a card, to read or to write on. Both are set and drawn the same way, so nothing moves as
/// writing starts or ends.
struct PageView: View {
    let blocks: [Block]
    /// `nil` when the page is only being read.
    var editor: PageEditor?
    let palette: CardPalette
    let face: Typeface
    /// Shown faintly on a page with nothing on it.
    let prompt: String

    var body: some View {
        let tuning = Tuning.shared.values
        let metrics = PageMetrics(blocks, tuning)
        PageLayout(metrics: metrics) {
            ForEach(metrics.groups) { group in
                decoration(group, tuning)
                    .accessibilityHidden(true)
                    .layoutValue(key: PageLayout.Slot.self, value: .group(group.blocks))
            }
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                BlockView(
                    block: block,
                    place: metrics.places[index],
                    editor: editor,
                    palette: palette,
                    face: face,
                    tuning: tuning,
                    prompt: blocks.count == 1 && block.text.isEmpty ? prompt : nil
                )
                .layoutValue(key: PageLayout.Slot.self, value: .block(index))
                .transition(.identity)
            }
        }
        .background {
            if let editor {
                GeometryReader { page in
                    // A scroll view keeps clicks under a short page to itself. As a background, this reaches down
                    // to them without making the page any taller.
                    ClickCatcher(editor: editor).frame(height: max(page.size.height, editor.viewport.height))
                }
            }
        }
    }

    @ViewBuilder
    private func decoration(_ group: PageMetrics.Group, _ tuning: PageTuning) -> some View {
        switch group.id.decoration {
        case .focus:
            Capsule()
                .fill(palette.ink)
                .frame(width: tuning.focusWidth)
                .padding(.vertical, -tuning.focusReach)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .block:
            RoundedRectangle(cornerRadius: Radius.field)
                .fill(palette.inset)
                .padding(.vertical, -tuning.blockEnds)
        }
    }
}

/// Stacks the blocks, and stretches each decoration behind the blocks it goes with.
private struct PageLayout: Layout {
    enum Slot: LayoutValueKey {
        case block(Int)
        case group(Range<Int>)

        static let defaultValue: Slot? = nil
    }

    let metrics: PageMetrics

    /// The top and bottom of each block.
    private func rows(_ subviews: Subviews, width: CGFloat?) -> [Int: ClosedRange<CGFloat>] {
        var heights: [Int: CGFloat] = [:]
        for subview in subviews {
            guard case .block(let index) = subview[Slot.self] else { continue }
            heights[index] = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        var rows: [Int: ClosedRange<CGFloat>] = [:]
        var y: CGFloat = 0
        for (index, place) in metrics.places.enumerated() {
            y += place.above
            let height = heights[index] ?? 0
            rows[index] = y...y + height
            y += height
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 504, height: 0)).width
        let rows = rows(subviews, width: width)
        return CGSize(width: width, height: (rows[metrics.places.count - 1]?.upperBound ?? 0) + metrics.below)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = rows(subviews, width: bounds.width)
        for subview in subviews {
            let row: ClosedRange<CGFloat>? = switch subview[Slot.self] {
            case .block(let index): rows[index]
            case .group(let blocks):
                if let first = rows[blocks.lowerBound], let last = rows[blocks.upperBound - 1] {
                    first.lowerBound...last.upperBound
                } else {
                    nil
                }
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
    let tuning: PageTuning
    let prompt: String?

    @State private var codeWidth: CGFloat = 0

    /// Fills the page's width.
    private func separator(_ weight: Block.Weight) -> some View {
        SeparatorLine(weight: weight)
            .foregroundStyle(palette.separator(shade: tuning.separatorShade).color())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { editor?.frames[block.id] = $0 }
            .accessibilityElement()
            .accessibilityLabel("Separator")
    }

    private var style: TextStyle { tuning.style(block.kind, face) }

    private var look: TextLook {
        TextLook(style: style, ink: palette.font, pill: palette.pill, wraps: block.kind != .code)
    }

    var body: some View {
        if block.kind == .separator {
            separator(block.weight ?? .regular).transition(.identity)
        } else if block.kind == .code {
            code.transition(.identity)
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
            BlockTextEditor(block: block, editor: editor, look: look, leading: leading, trailing: trailing, label: label)
                .pointerStyle(.horizontalText)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { editor.frames[block.id] = $0 }
        } else {
            BlockText(text: block.text, look: look, leading: leading, trailing: trailing)
                .accessibilityElement()
                .accessibilityLabel(block.text.string)
                .accessibilityAddTraits(block.kind.isHeading ? .isHeader : .isStaticText)
                .accessibilityHidden(block.text.isBlank)
        }
    }

    private var label: String {
        switch block.kind {
        case .title: "Title"
        case .subtitle: "Subtitle"
        case .heading: "Heading"
        case .strong: "Strong"
        case .body: "Body"
        case .bullet: "Bullet"
        case .code: "Code"
        case .separator: "Separator"
        }
    }

    /// Level with the middle of the first line's small letters.
    private var bullet: some View {
        let font = style.nsFont
        let size = tuning.bulletDot
        return Group {
            if block.level == 1 {
                Circle().strokeBorder(palette.ink, lineWidth: 1.25)
            } else {
                Circle().fill(palette.ink)
            }
        }
        .frame(width: size, height: size)
        .offset(x: place.leading - tuning.bulletIndent / 2 - size / 2 - 1, y: look.baseline - (font.xHeight + size) / 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var code: some View {
        ScrollView(.horizontal) {
            // A click past the end of a line still lands in the code.
            text(look).frame(minWidth: codeWidth, alignment: .leading)
        }
        .scrollIndicators(.never)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { codeWidth = $0 }
        .padding(tuning.codePadding)
        .overlay(RoundedRectangle(cornerRadius: Radius.field).strokeBorder(palette.border).allowsHitTesting(false))
    }
}

/// A line across the page, in the current foreground style. Its shapes are Craft's.
struct SeparatorLine: View {
    let weight: Block.Weight
    /// Between the dots of the lightest one.
    var dotGap: CGFloat = 10

    /// The same for every weight, so that changing it moves nothing.
    private static let height: CGFloat = 4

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
