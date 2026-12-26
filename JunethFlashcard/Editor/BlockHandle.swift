import SwiftUI

/// A block being dragged up or down the page.
struct BlockDrag: Equatable {
    /// The one it's held by.
    let id: Block.ID
    /// All that move along, in order.
    let ids: [Block.ID]
    /// From the first block's top down to where it was picked up.
    let grip: CGFloat
    /// Where the page started when it was picked up.
    let pageTop: CGFloat
    /// How tall each block was then. The ones that go in and out of the title's place change.
    let heights: [Block.ID: CGFloat]
    /// How far down the window the pointer is.
    var pointer: CGFloat
    /// The block's place on the page if it were dropped now.
    var index: Int
}

/// The dots beside a block, which drag it to another place on the page. They show by the one the pointer is level
/// with, or else the one with the caret in it.
struct BlockHandle: View {
    let id: Block.ID
    let editor: PageEditor
    let palette: CardPalette

    @GestureState private var isHeld = false

    static let size = CGSize(width: 18, height: 24)

    var body: some View {
        let isDragged = editor.drag?.id == id
        let isShown = (editor.drag?.id ?? editor.hovered ?? editor.page.focus) == id
        dots
            .foregroundStyle(palette.muted)
            .frame(width: Self.size.width, height: Self.size.height)
            .lightsUp(in: .rect(cornerRadius: 6), palette.hoverLight)
            .opacity(isShown ? 1 : 0)
            .animation(Motion.state, value: isShown)
            // A click is still one beside the line.
            .gesture(move.exclusively(before: SpatialTapGesture(coordinateSpace: .global).onEnded { editor.click(at: $0.location) }))
            .onChange(of: isHeld) { if !isHeld { editor.drop() } }
            .task(id: isDragged && editor.scrollSpeed != 0) {
                while isDragged, editor.scrollSpeed != 0, !Task.isCancelled {
                    editor.scrollWithDrag()
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
            .pointerStyle(isDragged ? .grabActive : .grabIdle)
            .accessibilityHidden(true)
    }

    private var dots: some View {
        HStack(spacing: 3) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 3, height: 3) }
                }
            }
        }
    }

    private var move: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .updating($isHeld) { _, isHeld, _ in isHeld = true }
            .onChanged {
                if editor.drag == nil { editor.pickUp(id, at: $0.startLocation.y) }
                editor.carry(to: $0.location.y)
            }
    }
}
