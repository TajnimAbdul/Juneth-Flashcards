import SwiftUI

extension EnvironmentValues {
    /// Where the images on cards come from.
    @Entry var pictures: PictureStore?
    /// Set where an image can be enlarged.
    @Entry var enlarger: Enlarger?
}

/// Enlarges an image on the card that's being studied.
struct Enlarger {
    /// The block it's in while it's enlarged. It isn't on the card then.
    var current: Block.ID?
    /// Takes where it is on the card, in global coordinates.
    let open: (Block.ID, Picture, CGRect) -> Void
}

/// An image with round corners. It fills whatever space it's given.
struct PictureView: View {
    let picture: Picture
    let palette: CardPalette

    @Environment(\.pictures) private var pictures
    @State private var loaded: CGImage?
    @State private var isMissing = false

    static let shape = RoundedRectangle(cornerRadius: Radius.field)

    var body: some View {
        Color.clear
            .overlay {
                if let image = loaded ?? pictures?.cached(picture) {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill()
                } else {
                    Rectangle().fill(palette.inset)
                    if isMissing {
                        Image(systemName: "photo.badge.exclamationmark").font(.system(size: 22)).foregroundStyle(palette.muted)
                    }
                }
            }
            .clipShape(Self.shape)
            // A white image would have no edge on a white card.
            .overlay(Self.shape.strokeBorder(palette.border))
            .task(id: picture.file) {
                loaded = await pictures?.load(picture)
                isMissing = loaded == nil
            }
    }
}

/// Gives an image its place on a page: as wide as the page, with the image in the middle.
struct PictureFrame: Layout {
    let picture: Picture

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 504, height: 0)).width
        return CGSize(width: width, height: picture.frame(in: width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = picture.frame(in: bounds.width)
        for subview in subviews { subview.place(at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top, proposal: ProposedViewSize(size)) }
    }
}

/// The sizes an image can have, on glass over the one that's selected. It's drawn over the whole window, so that it stays
/// in sight while the card is scrolled.
struct PictureBar: View {
    let editor: PageEditor
    let palette: StudyPalette

    private static let height: CGFloat = 36
    private static let inset: CGFloat = 10

    var body: some View {
        GeometryReader { window in
            let corner = window.frame(in: .global).origin
            if let block = editor.selectedPicture, let place = place(of: block.id) {
                bar(block)
                    .position(x: place.x - corner.x, y: place.y - corner.y)
                    .id(block.id)
                    .transition(.opacity.animation(Motion.state))
            }
        }
    }

    @ViewBuilder
    private func bar(_ block: Block) -> some View {
        if let size = block.picture?.size {
            HStack(spacing: 2) {
                ForEach(Picture.Size.allCases) { choice in
                    Button { editor.resize(block.id, to: choice) } label: {
                        Text(choice.name)
                            .textStyle(.label)
                            .padding(.horizontal, 12)
                            .frame(height: Self.height - 8)
                            .lightsUp(in: .capsule, palette.hoverLight)
                            .background(choice == size ? palette.controlSelected : .clear, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(choice == size ? .isSelected : [])
                }
            }
            .foregroundStyle(palette.text)
            .padding(4)
            .glassEffect(.regular.tint(palette.control), in: .capsule)
            .environment(\.colorScheme, palette.sheetScheme)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { editor.barFrame = $0 }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Image size")
        }
    }

    /// In global coordinates. Along the bottom of the image, or of the part of it that's in sight. A small image has it underneath.
    private func place(of id: Block.ID) -> CGPoint? {
        guard let frame = editor.frames[id] else { return nil }
        if frame.height < 2 * Self.height { return CGPoint(x: frame.midX, y: frame.maxY + Self.inset + Self.height / 2) }
        let bottom = min(frame.maxY, max(editor.viewport.maxY, editor.viewport.minY + Self.height))
        let y = bottom - Self.inset - Self.height / 2
        return y < frame.minY ? nil : CGPoint(x: frame.midX, y: y)
    }
}
