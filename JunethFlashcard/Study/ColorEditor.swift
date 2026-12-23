import AppKit
import SwiftUI

/// Mixes any colour: from a grid, a field of shades or sliders, by number, from the screen, or from saved swatches.
struct ColorEditor: View {
    let card: Card.ID
    @Binding var color: RGB
    let palette: StudyPalette

    private enum Mode: CaseIterable {
        case grid, spectrum, sliders

        var label: String {
            switch self {
            case .grid: "Grid"
            case .spectrum: "Spectrum"
            case .sliders: "Sliders"
            }
        }
    }

    private enum Numbers: String, CaseIterable {
        case hsb = "HSB", rgb = "RGB"
    }

    @State private var mode = Mode.sliders
    @State private var numbers = Numbers.hsb
    /// Kept beside `color`, which can't hold the hue of a grey.
    @State private var hsb: HSB
    @AppStorage(SavedColors.storageKey) private var saved = SavedColors.standard

    /// Every mode is this tall, so the panel doesn't change size between them.
    private static let mixerHeight: CGFloat = 3 * ColorSlider.height + 2 * Spacing.sm

    init(card: Card.ID, color: Binding<RGB>, palette: StudyPalette) {
        self.card = card
        _color = color
        self.palette = palette
        _hsb = State(initialValue: HSB(color.wrappedValue))
    }

    var body: some View {
        VStack(spacing: Spacing.md) {
            modes
            mixer.frame(height: Self.mixerHeight)
            values
            swatches
        }
        .onChange(of: color) { _, value in
            if hsb.rgb.hex != value.hex { hsb = HSB(value, keeping: hsb) }
        }
    }

    private var mixed: Binding<HSB> {
        Binding { hsb } set: { newValue in
            hsb = newValue
            color = newValue.rgb
        }
    }

    private var picked: Binding<RGB> {
        Binding { color } set: { mixed.wrappedValue = HSB($0, keeping: hsb) }
    }

    // MARK: Modes

    private var modes: some View {
        HStack(spacing: 0) {
            ForEach(Mode.allCases, id: \.self) { option in
                let isActive = option == mode
                Button { mode = option } label: {
                    icon(option)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .lightsUp(in: .capsule, palette.hoverLight)
                        .background { if isActive { Capsule().fill(.white.opacity(0.7)) } }
                }
                .buttonStyle(.plain)
                .help(option.label)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(isActive ? .isSelected : [])
            }
        }
        .padding(2)
        .background(palette.text.opacity(0.12), in: .capsule)
    }

    /// Small pictures of each mode, the same in light and dark.
    private func icon(_ mode: Mode) -> some View {
        Group {
            switch mode {
            case .grid:
                VStack(spacing: 1.5) {
                    ForEach(0..<3) { row in
                        HStack(spacing: 1.5) {
                            ForEach(0..<4) { column in
                                RoundedRectangle(cornerRadius: 1)
                                    .fill(Color(white: Double(row) * 0.28 + Double(column) * 0.09))
                            }
                        }
                    }
                }
            case .spectrum:
                RoundedRectangle(cornerRadius: 2)
                    .fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.2)], startPoint: .top, endPoint: .bottom))
            case .sliders:
                VStack(spacing: 1.5) {
                    Capsule().fill(LinearGradient(colors: ColorSlider.hues(), startPoint: .leading, endPoint: .trailing))
                    Capsule().fill(LinearGradient(colors: [Color(white: 0.85), .black], startPoint: .leading, endPoint: .trailing))
                    Capsule().fill(LinearGradient(colors: [.black, Color(white: 0.75)], startPoint: .leading, endPoint: .trailing))
                }
            }
        }
        .padding(2.5)
        .frame(width: 24, height: 19)
        .background(.white, in: .rect(cornerRadius: 4))
        .compositingGroup()
        .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
    }

    @ViewBuilder
    private var mixer: some View {
        switch mode {
        case .grid:
            ColorGrid(color: picked)
        case .spectrum:
            VStack(spacing: Spacing.sm) {
                ShadeField(hsb: mixed)
                hueSlider
            }
        case .sliders:
            VStack(spacing: Spacing.sm) {
                hueSlider
                ColorSlider(
                    label: "Saturation",
                    value: mixed.saturation,
                    colors: [0, 1].map { HSB(hue: hsb.hue, saturation: $0, brightness: hsb.brightness).rgb.color() },
                    knob: color
                )
                ColorSlider(
                    label: "Brightness",
                    value: mixed.brightness,
                    colors: [0, 1].map { HSB(hue: hsb.hue, saturation: hsb.saturation, brightness: $0).rgb.color() },
                    knob: color
                )
            }
        }
    }

    private var hueSlider: some View {
        // Shows some colour even when the one being mixed is grey or black.
        ColorSlider(
            label: "Hue",
            value: mixed.hue,
            colors: ColorSlider.hues(saturation: max(0.4, hsb.saturation), brightness: max(0.65, hsb.brightness)),
            knob: color,
            steps: 360
        )
    }

    // MARK: Values

    private var values: some View {
        HStack(spacing: Spacing.sm) {
            HexField(label: "Color", card: card, color: picked, palette: palette)
            HStack(spacing: Spacing.xs) {
                Menu {
                    Picker("Values", selection: $numbers) {
                        ForEach(Numbers.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.muted)
                        .frame(width: 18, height: 24)
                        .lightsUp(in: .rect(cornerRadius: 6), palette.hoverLight)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Switch between HSB and RGB")
                .accessibilityLabel("Number format")

                switch numbers {
                case .hsb:
                    number("H", "Hue", mixed.hue, 360)
                    number("S", "Saturation", mixed.saturation, 100)
                    number("B", "Brightness", mixed.brightness, 100)
                case .rgb:
                    number("R", "Red", picked.red, 255)
                    number("G", "Green", picked.green, 255)
                    number("B", "Blue", picked.blue, 255)
                }
            }
            .padding(.leading, Spacing.xs)
            .padding(.trailing, Spacing.sm)
            .frame(height: 32)
            .background(palette.field, in: .rect(cornerRadius: Radius.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.field).strokeBorder(palette.fieldBorder))

            Button(action: sampleScreen) {
                Image(systemName: "eyedropper")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.text)
                    .frame(width: 32, height: 32)
                    .lightsUp(in: .rect(cornerRadius: Radius.field), palette.hoverLight)
                    .background(palette.text.opacity(0.10), in: .rect(cornerRadius: Radius.field))
            }
            .buttonStyle(.plain)
            .help("Pick a color from the screen")
            .accessibilityLabel("Pick a color from the screen")
        }
    }

    private func number(_ letter: String, _ label: String, _ value: Binding<Double>, _ scale: Double) -> some View {
        NumberField(letter: letter, label: label, value: value, scale: scale, palette: palette)
            // A field for hue doesn't become one for red.
            .id(label)
    }

    private func sampleScreen() {
        let target = picked
        NSColorSampler().show { sample in
            if let sample, let value = RGB(sample) { target.wrappedValue = value }
        }
    }

    // MARK: Saved swatches

    private static let swatchSize: CGFloat = 24
    private static let columns = Array(repeating: GridItem(.fixed(swatchSize), spacing: 15), count: 7)

    private var swatches: some View {
        LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 10) {
            ForEach(saved.colors, id: \.hex) { swatch in
                Button { picked.wrappedValue = swatch } label: {
                    Color.clear
                        .frame(width: Self.swatchSize, height: Self.swatchSize)
                        .lightsUp(in: .circle, palette.hoverLight)
                        .background(swatch.color(), in: .circle)
                        .overlay(Circle().strokeBorder(palette.text.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .contextMenu { Button("Remove", role: .destructive) { saved.remove(swatch) } }
                .help("\(swatch.hex). Right-click to remove.")
                .accessibilityLabel("Saved color \(swatch.hex)")
            }
            Button { saved.add(color) } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(palette.muted)
                    .frame(width: Self.swatchSize, height: Self.swatchSize)
                    .lightsUp(in: .circle, palette.hoverLight)
                    .background(palette.text.opacity(0.10), in: .circle)
            }
            .buttonStyle(.plain)
            .disabled(saved.contains(color))
            .help("Save this color")
            .accessibilityLabel("Save this color")
        }
    }
}

// MARK: - Controls

/// A thick capsule of colour with a round knob.
private struct ColorSlider: View {
    let label: String
    @Binding var value: Double
    let colors: [Color]
    let knob: RGB
    var steps = 100.0

    static let height: CGFloat = 32
    private static let knobSize: CGFloat = 28

    static func hues(saturation: Double = 0.9, brightness: Double = 0.95) -> [Color] {
        (0...6).map { HSB(hue: Double($0) / 6, saturation: saturation, brightness: brightness).rgb.color() }
    }

    var body: some View {
        GeometryReader { track in
            // The knob stays inside the track, so its centre travels a little less than the full width.
            let inset = Self.height / 2
            let travel = max(1, track.size.width - 2 * inset)
            Capsule()
                .fill(LinearGradient(
                    colors: colors,
                    startPoint: UnitPoint(x: inset / track.size.width, y: 0.5),
                    endPoint: UnitPoint(x: 1 - inset / track.size.width, y: 0.5)
                ))
                .overlay(Capsule().strokeBorder(.black.opacity(0.10)))
                .overlay(alignment: .leading) {
                    ColorKnob(color: knob, size: Self.knobSize)
                        .offset(x: inset - Self.knobSize / 2 + travel * value)
                }
                .contentShape(.capsule)
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    value = min(1, max(0, (drag.location.x - inset) / travel))
                })
        }
        .frame(height: Self.height)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((value * steps).rounded()))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(1, value + 0.05)
            case .decrement: value = max(0, value - 0.05)
            @unknown default: break
            }
        }
    }
}

private struct ColorKnob: View {
    let color: RGB
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(color.color())
            .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
            .allowsHitTesting(false)
    }
}

/// Every shade of one hue: saturation across, brightness up.
private struct ShadeField: View {
    @Binding var hsb: HSB

    private static let knobSize: CGFloat = 20

    var body: some View {
        GeometryReader { field in
            let size = field.size
            RoundedRectangle(cornerRadius: Radius.field)
                .fill(LinearGradient(
                    colors: [.white, HSB(hue: hsb.hue, saturation: 1, brightness: 1).rgb.color()],
                    startPoint: .leading,
                    endPoint: .trailing
                ))
                .overlay(
                    LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                        .clipShape(.rect(cornerRadius: Radius.field))
                )
                .overlay(RoundedRectangle(cornerRadius: Radius.field).strokeBorder(.black.opacity(0.10)))
                .overlay {
                    ColorKnob(color: hsb.rgb, size: Self.knobSize)
                        .position(x: hsb.saturation * size.width, y: (1 - hsb.brightness) * size.height)
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    hsb.saturation = min(1, max(0, drag.location.x / size.width))
                    hsb.brightness = min(1, max(0, 1 - drag.location.y / size.height))
                })
        }
        // The sliders and numbers do the same job with the keyboard and VoiceOver.
        .accessibilityHidden(true)
    }
}

/// Greys along the top, then each hue from pale to deep. Drag across it to try colours out.
private struct ColorGrid: View {
    @Binding var color: RGB

    private static let columns = 12
    private static let shades: [(saturation: Double, brightness: Double)] = [
        (0.15, 1), (0.35, 1), (0.60, 0.98), (0.85, 0.90), (0.90, 0.65), (0.90, 0.40)
    ]
    private static let rows: [[RGB]] = [
        (0..<columns).map { HSB(hue: 0, saturation: 0, brightness: 1 - Double($0) / Double(columns - 1)).rgb }
    ] + shades.map { shade in
        (0..<columns).map {
            HSB(hue: Double($0) / Double(columns), saturation: shade.saturation, brightness: shade.brightness).rgb
        }
    }

    var body: some View {
        GeometryReader { grid in
            let cell = CGSize(width: grid.size.width / CGFloat(Self.columns), height: grid.size.height / CGFloat(Self.rows.count))
            Canvas { context, _ in
                var selection: CGRect?
                for (row, colors) in Self.rows.enumerated() {
                    for (column, option) in colors.enumerated() {
                        let frame = CGRect(
                            x: CGFloat(column) * cell.width, y: CGFloat(row) * cell.height, width: cell.width, height: cell.height
                        )
                        // A little larger, so no seams show between cells.
                        context.fill(Path(frame.insetBy(dx: -0.5, dy: -0.5)), with: .color(option.color()))
                        if option.hex == color.hex { selection = frame }
                    }
                }
                if let selection {
                    let outline = Path(roundedRect: selection.insetBy(dx: 1, dy: 1), cornerRadius: 3)
                    context.stroke(outline, with: .color(.black.opacity(0.35)), lineWidth: 3.5)
                    context.stroke(outline, with: .color(.white), lineWidth: 2)
                }
            }
            .clipShape(.rect(cornerRadius: Radius.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.field).strokeBorder(.black.opacity(0.10)))
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let column = min(Self.columns - 1, max(0, Int(drag.location.x / cell.width)))
                let row = min(Self.rows.count - 1, max(0, Int(drag.location.y / cell.height)))
                color = Self.rows[row][column]
            })
        }
        // The sliders and numbers do the same job with the keyboard and VoiceOver.
        .accessibilityHidden(true)
    }
}

/// One part of a colour as a whole number, applied as it's typed.
private struct NumberField: View {
    let letter: String
    let label: String
    @Binding var value: Double
    let scale: Double
    let palette: StudyPalette

    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var number: Int { Int((value * scale).rounded()) }

    var body: some View {
        HStack(spacing: 2) {
            Text(letter).foregroundStyle(palette.muted).accessibilityHidden(true)
            TextField(label, text: $text)
                .textFieldStyle(.plain)
                .labelsHidden()
                .foregroundStyle(palette.text)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
        }
        .font(Font(TextStyle.monoField.nsFont))
        .frame(maxWidth: .infinity)
        .onAppear { text = String(number) }
        .onChange(of: text) { _, typed in
            guard isFocused, let typed = Int(typed), typed != number else { return }
            value = min(1, max(0, Double(typed) / scale))
            // Out of range: show what it was held to.
            if number != typed { text = String(number) }
        }
        .onChange(of: number) { _, number in
            if Int(text) != number { text = String(number) }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused { text = String(number) }
        }
        .onSubmit { text = String(number) }
    }
}
