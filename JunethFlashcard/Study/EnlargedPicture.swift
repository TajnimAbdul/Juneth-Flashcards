import SwiftUI

/// An image that grows off the card to fill the window, and goes back to its place when it's closed.
struct EnlargedPicture: View {
    struct Item: Equatable {
        let block: Block.ID
        let picture: Picture
        /// Where it is on the card, in global coordinates.
        let start: CGRect
    }

    let item: Item
    let palette: CardPalette
    let window: CGSize
    /// Turns false to send it back.
    let isOpen: Bool
    /// Called once it's back in its place.
    let onClose: () -> Void
    let close: () -> Void

    @Environment(\.pictures) private var pictures
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isGrown = false
    @State private var whole: CGImage?

    private static let margin: CGFloat = 48
    /// A small image is only blown up this far.
    private static let mostScale: CGFloat = 2

    private var target: CGRect {
        let image = CGSize(width: max(1, item.picture.width), height: max(1, item.picture.height))
        let room = CGSize(width: max(100, window.width - 2 * Self.margin), height: max(100, window.height - 2 * Self.margin))
        let scale = min(room.width / image.width, room.height / image.height, Self.mostScale)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: (window.width - size.width) / 2, y: (window.height - size.height) / 2, width: size.width, height: size.height)
    }

    var body: some View {
        let frame = isGrown || reduceMotion ? target : item.start
        ZStack(alignment: .topLeading) {
            Color.black.opacity(isGrown ? 0.6 : 0)
            PictureView(picture: item.picture, palette: palette)
                .overlay {
                    if let whole {
                        Image(decorative: whole, scale: 1).resizable().interpolation(.high).scaledToFill()
                            .frame(width: frame.width, height: frame.height)
                            .clipShape(PictureView.shape)
                    }
                }
                .frame(width: frame.width, height: frame.height)
                .shadow(color: .black.opacity(isGrown ? 0.35 : 0), radius: 30, y: 12)
                .opacity(reduceMotion && !isGrown ? 0 : 1)
                .offset(x: frame.minX, y: frame.minY)
        }
        .frame(width: window.width, height: window.height, alignment: .topLeading)
        .contentShape(.rect)
        .onTapGesture(perform: close)
        .pointerStyle(.zoomOut)
        .background {
            Button("Close image", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
        }
        .accessibilityElement()
        .accessibilityLabel("Enlarged image")
        .accessibilityAddTraits([.isImage, .isButton, .isModal])
        .accessibilityAction(.default, close)
        .onAppear { withAnimation(Motion.settle(reduceMotion ? 0.18 : 0.42)) { isGrown = true } }
        .onChange(of: isOpen) { _, isOpen in
            guard !isOpen else { return }
            withAnimation(Motion.settle(reduceMotion ? 0.18 : 0.34), completionCriteria: .logicallyComplete) { isGrown = false } completion: { onClose() }
        }
        .task { whole = await pictures?.loadWhole(item.picture) }
    }
}
