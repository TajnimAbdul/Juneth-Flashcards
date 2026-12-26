import SwiftUI

/// The card on the stage. Each side is a page of blocks.
struct Flashcard: View {
    let card: Card
    let deck: Deck
    let isFlipped: Bool
    /// The most height the card can take up.
    var room = CGFloat.infinity
    /// Set while the learner writes on the side that's showing.
    var editor: PageEditor?
    /// An old version to show instead of what's on the card now.
    var preview: VersionPreview?
    var showQuestion: () -> Void = {}

    @Environment(\.colorScheme) private var colorScheme
    @State private var headerHeight: CGFloat = 0
    @State private var pageHeight: CGFloat = 0

    var body: some View {
        FlipCard(isFlipped: isFlipped) {
            side(.front, "Question", trailing: newTag, unwritten: "No question written yet")
        } back: {
            side(.back, "Answer", trailing: backToQuestion, unwritten: "No answer written yet")
        }
    }

    private var palette: CardPalette { CardPalette(deck.style, colorScheme) }
    private var face: Typeface { deck.style.typeface ?? .cardDefault }

    private func side(_ side: Card.Side, _ label: String, trailing: some View, unwritten: String) -> some View {
        let editor = editor?.side == side ? editor : nil
        // Switching cards fades from one view to the next, which the GPU does. Left alone, SwiftUI would
        // blend the old and new text on the CPU for every frame.
        return ZStack {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                HStack(spacing: Spacing.sm) {
                    Group {
                        DeckBadge(title: deck.title, palette: palette, face: face)
                        Text(label).textStyle(.mono.face(face)).foregroundStyle(palette.muted)
                    }
                    // While editing, a click here is one at the top of the card.
                    .allowsHitTesting(editor == nil)
                    Spacer(minLength: 0)
                    trailing
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { headerHeight = $0 }
                Group {
                    if let editor {
                        // Always scrolls, as changing views midway would lose the caret.
                        ScrollView {
                            page(editor.arranged, editor: editor, prompt: label)
                                .onGeometryChange(for: CGFloat.self, of: \.size.height) { pageHeight = $0 }
                                .padding(.horizontal, PageView.margin.width)
                                .padding(.vertical, PageView.margin.height)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .contentShape(.rect)
                        .onContinuousHover(coordinateSpace: .global) { phase in
                            if case .active(let point) = phase { editor.hover(at: point) } else { editor.hover(at: nil) }
                        }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                            editor.viewport = $0.insetBy(dx: PageView.margin.width, dy: PageView.margin.height)
                        }
                        .padding(.horizontal, -PageView.margin.width)
                        .padding(.vertical, -PageView.margin.height)
                        // A new line shows at once, while the card is still growing to hold it.
                        .scrollClipDisabled(fits)
                        .onChange(of: fits, initial: true) { _, fits in editor.fits = fits }
                        .transition(.identity)
                    } else {
                        // Scrolls only when the text is taller than the stage.
                        ViewThatFits(in: .vertical) {
                            readPage(side, prompt: label, unwritten: unwritten)
                            ScrollView { readPage(side, prompt: label, unwritten: unwritten) }
                        }
                        .id(preview?.version.id)
                        .transition(.identity)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .id(card.id)
            .transition(.opacity)
        }
        .environment(\.isFaceUp, isFlipped == (side == .back))
        .contentTransition(.identity)
        .padding(Spacing.card)
        .background {
            if let editor { ClickCatcher(editor: editor) }
        }
        // A taller card's text keeps its height while it fades, so it would hang out of a card that's shrinking.
        .clipShape(.rect(cornerRadius: Radius.card))
        .background(palette.background, in: .rect(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(palette.border))
        .floatingShadow(dark: colorScheme == .dark)
        .contentShape(.rect(cornerRadius: Radius.card))
    }

    /// Whether the side being edited can be seen whole.
    private var fits: Bool { pageHeight + headerHeight + Spacing.lg + 2 * Spacing.card <= room }

    private func readPage(_ side: Card.Side, prompt: String, unwritten: String) -> some View {
        let shown = preview?[side], blocks = shown?.blocks ?? card[side]
        return page(blocks, prompt: blocks.isBlank ? unwritten : prompt, marks: shown?.marks ?? [:])
    }

    private func page(_ blocks: [Block], editor: PageEditor? = nil, prompt: String, marks: [Block.ID: BlockMark] = [:]) -> some View {
        PageView(blocks: blocks, editor: editor, palette: palette, face: face, prompt: prompt, marks: marks)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var newTag: some View {
        if card.isNew, preview == nil { NewTag(palette: palette, face: face) }
    }

    private var backToQuestion: some View {
        Button(action: showQuestion) {
            Text("Back to question")
                .textStyle(.label.face(face))
                .foregroundStyle(palette.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .lightsUp(in: .capsule, palette.hoverLight)
                // The light reaches past the text, which stays in line with the card's edge.
                .padding(.horizontal, -10)
                .padding(.vertical, -6)
        }
        .buttonStyle(.plain)
        .staysPut()
    }
}

extension View {
    /// Something on the card that it can't be dragged by. A button holds on to the mouse until it's let go, and
    /// only then would the card get the drag, all at once, and jump there.
    func staysPut() -> some View {
        gesture(DragGesture(minimumDistance: 3)).pointerStyle(.default)
    }
}

/// Passes on clicks that miss a card's text while it's being written.
struct ClickCatcher: View {
    let editor: PageEditor

    var body: some View {
        Color.clear
            .contentShape(.rect)
            .selectsBlocks(editor) { editor.click(at: $0) }
            .accessibilityHidden(true)
    }
}

extension View {
    /// Selects whole blocks with a drag that doesn't start in any text, and does something else with a click. Both are in
    /// global coordinates.
    func selectsBlocks(_ editor: PageEditor?, click: @escaping (CGPoint) -> Void) -> some View {
        modifier(BlockBand(editor: editor, click: click))
    }
}

private struct BlockBand: ViewModifier {
    let editor: PageEditor?
    let click: (CGPoint) -> Void

    @GestureState private var isHeld = false

    func body(content: Content) -> some View {
        let isScrolling = isHeld && editor?.scrollSpeed != 0
        content
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .updating($isHeld) { _, isHeld, _ in isHeld = true }
                    .onChanged { editor?.dragBand(from: $0.startLocation.y, to: $0.location.y) }
                    .exclusively(before: SpatialTapGesture(coordinateSpace: .global).onEnded { click($0.location) }),
                isEnabled: editor != nil
            )
            .onChange(of: isHeld) { if !isHeld { editor?.endBand() } }
            .task(id: isScrolling) {
                while isScrolling, editor?.scrollSpeed != 0, !Task.isCancelled {
                    editor?.scrollWithDrag()
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
    }
}

/// Shown when every card in the session is done.
struct QueueCompleteCard: View {
    let restart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            MessageBadge(title: "Queue complete", symbol: "checkmark.circle")
            Text("All cards in this study queue are reviewed").textStyle(.headline).foregroundStyle(Color.ink)
            Text("Select any card from the Reviewed list on the left to revisit it, or restart the study queue.")
                .textStyle(.body)
                .foregroundStyle(Color.inkMuted)
            Button(action: restart) {
                Label("Restart study queue", systemImage: "arrow.counterclockwise")
                    .textStyle(.label)
                    .foregroundStyle(Color.onInk)
                    .padding(.horizontal, Spacing.lg)
                    .frame(height: 36)
                    .lightsUp(in: .capsule, .onInk.opacity(0.16))
                    .background(Color.ink, in: .capsule)
            }
            .buttonStyle(.plain)
            .padding(.top, Spacing.xs)
        }
        .modifier(MessageCard())
    }
}

/// Takes the card's place in a deck that has none.
struct EmptyDeckCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            MessageBadge(title: "Empty deck", symbol: "rectangle.on.rectangle.slash")
            Text("This deck has no cards yet").textStyle(.headline).foregroundStyle(Color.ink)
            Text("Click the + in the bottom left corner to write the first one.")
                .textStyle(.body)
                .foregroundStyle(Color.inkMuted)
        }
        .modifier(MessageCard())
    }
}

private struct MessageBadge: View {
    let title: String
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .textStyle(.labelSmall)
            .foregroundStyle(Color.inkMuted)
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.xs)
            .background(Color.surfaceLow, in: .capsule)
    }
}

private struct MessageCard: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .padding(Spacing.card)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surfaceCard, in: .rect(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.hairline))
            .floatingShadow(dark: colorScheme == .dark)
    }
}
