import SwiftUI

/// A sheet of glass for picking one of a deck's colours: ready-made choices first, then any colour at all.
struct ColorPickerPanel: View {
    let target: StyleColor
    let card: Card.ID
    /// `nil` follows the app's light or dark default.
    @Binding var choice: RGB?
    let palette: StudyPalette
    let close: () -> Void

    @State private var isCustomizing = false

    static let width: CGFloat = 290

    private var color: RGB { target.value(in: palette.card) }

    var body: some View {
        VStack(spacing: 0) {
            header
            if isCustomizing {
                ColorEditor(card: card, color: customColor, palette: palette)
                    .transition(.opacity)
            } else {
                presets
                    .transition(.opacity)
            }
        }
        .padding(Spacing.md)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(shape)
        // Keeps clicks and drags between the controls from reaching what's underneath.
        .contentShape(shape)
        .gesture(DragGesture(minimumDistance: 0))
        .glassEffect(.regular.tint(palette.sheet), in: shape)
        .environment(\.colorScheme, palette.sheetScheme)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(target.pickerTitle)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.card) }

    private var customColor: Binding<RGB> {
        Binding { color } set: { newValue in
            // Fields echo the value they're given. Only a real change becomes a custom colour.
            if newValue.hex != color.hex { choice = newValue }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: Spacing.xs) {
                if isCustomizing {
                    Button { show(custom: false) } label: {
                        Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).foregroundStyle(palette.muted)
                    }
                    .buttonStyle(QuietCircleButtonStyle(diameter: 22))
                    .padding(.leading, -Spacing.xs)
                    .help("Back to the ready-made colors")
                    .accessibilityLabel("Back")
                }
                Text(isCustomizing ? "Select Color" : target.pickerTitle)
                    .textStyle(.title)
                    .foregroundStyle(palette.text)
                    .contentTransition(.identity)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(palette.muted)
                }
                .buttonStyle(QuietCircleButtonStyle(diameter: 20, fill: palette.text.opacity(0.14)))
                .keyboardShortcut(.cancelAction)
                .help("Close")
                .accessibilityLabel("Close")
            }
            .frame(height: 22)
            Rectangle().fill(palette.divider).frame(height: 1)
        }
        .padding(.bottom, Spacing.md)
    }

    private func show(custom: Bool) {
        withAnimation(Motion.settle(0.3)) { isCustomizing = custom }
    }

    // MARK: Ready-made colours

    private static let swatchSize: CGFloat = 34
    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 6)

    private var presets: some View {
        let options = target.presets(on: palette.card.card)
        let selected = choice.flatMap { choice in options.first { $0.color.hex == choice.hex } }
        return LazyVGrid(columns: Self.columns, spacing: 10) {
            swatch("Automatic", automaticFill, isSelected: choice == nil) { choice = nil }
            ForEach(options) { option in
                swatch(option.name, option.color.color(), isSelected: option.id == selected?.id) { choice = option.color }
            }
            swatch("Custom color", color.color(), isSelected: choice != nil && selected == nil) {
                show(custom: true)
            } icon: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(color.luminance > 0.45 ? Color.black.opacity(0.65) : .white.opacity(0.9))
            }
        }
        // Lines the outer circles up with the header.
        .padding(.horizontal, -4)
        .padding(.bottom, Spacing.xs)
    }

    /// Half the light default, half the dark one.
    private var automaticFill: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: target.standard(.light).color(), location: 0.5),
                .init(color: target.standard(.dark).color(), location: 0.5)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private func swatch(
        _ name: String,
        _ fill: some ShapeStyle,
        isSelected: Bool,
        action: @escaping () -> Void,
        @ViewBuilder icon: () -> some View = { EmptyView() }
    ) -> some View {
        Button(action: action) {
            ZStack { icon() }
                .frame(width: Self.swatchSize, height: Self.swatchSize)
                .lightsUp(in: .circle, palette.hoverLight, inset: isSelected ? 3 : 0)
                .background {
                    Circle().fill(fill)
                        .overlay(Circle().strokeBorder(palette.text.opacity(0.12)))
                        .padding(isSelected ? 3 : 0)
                }
                .overlay {
                    if isSelected { Circle().strokeBorder(palette.text.opacity(0.45), lineWidth: 2.5).padding(-2) }
                }
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
