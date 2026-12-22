import SwiftUI

/// Colours and typeface for the current card, on a sheet of glass that floats over the stage.
struct InspectorPanel: View {
    let card: Card
    let deck: Deck
    let palette: StudyPalette
    /// True while the panel fades out.
    let isFading: Bool
    let choosePainting: () -> Void

    @Environment(LibraryStore.self) private var store

    static let width: CGFloat = 280
    fileprivate static let hexWidth: CGFloat = 80
    private static let swatchSize = CGSize(width: 44, height: 28)

    var body: some View {
        // As tall as its content, and scrolls only in a window too short for it.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }.scrollIndicators(.never)
        }
        .frame(width: Self.width)
        .clipShape(shape)
        // Keeps drags between the controls from reaching a card underneath.
        .contentShape(shape)
        .gesture(DragGesture(minimumDistance: 0))
        .glassEffect(.regular.tint(palette.sheet), in: shape)
        .environment(\.colorScheme, palette.sheetScheme)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.card) }

    private var content: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("Style")
                .textStyle(.title)
                .foregroundStyle(palette.text)
                .accessibilityAddTraits(.isHeader)
            preview
            colors
            divider
            fonts
        }
        .padding(Spacing.md)
    }

    private var typeface: Typeface { card.style.typeface ?? .cardDefault }

    private var divider: some View { Rectangle().fill(palette.divider).frame(height: 1) }

    private var preview: some View {
        PaintingView(painting: deck.painting)
            .frame(height: 112)
            .overlay {
                VStack(alignment: .leading) {
                    Text("Custom Style").textStyle(.labelSmall.face(typeface)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    Text(card.mastery.progress.percentText)
                        .textStyle(.monoTiny.face(typeface))
                        .contentTransition(.numericText())
                        .opacity(0.7)
                }
                .foregroundStyle(palette.card.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, Spacing.sm)
                .frame(width: 96, height: 80, alignment: .leading)
                .background(palette.card.background, in: .rect(cornerRadius: Radius.tile))
                .overlay(RoundedRectangle(cornerRadius: Radius.tile).strokeBorder(Color.ink.opacity(0.10)))
                .shadow(color: .black.opacity(0.12), radius: 5, y: 3)
            }
            .clipShape(.rect(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.ink.opacity(0.10)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Card preview, \(card.mastery.progress.percentText) revealed")
    }

    private var colors: some View {
        VStack(spacing: Spacing.sm) {
            HStack {
                sectionTitle("Color")
                Spacer()
                Button { store.setStyle(CardStyle(typeface: card.style.typeface), for: card.id) } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 11, weight: .medium)).foregroundStyle(palette.muted)
                }
                .buttonStyle(QuietCircleButtonStyle(diameter: 24))
                .help("Reset colors")
                .accessibilityLabel("Reset card colors")
            }
            row("Backdrop") {
                HStack(spacing: Spacing.xs) {
                    if deck.painting.artwork != nil {
                        Button { store.setPainting(nil, forDeck: deck.id) } label: {
                            Image(systemName: "arrow.counterclockwise").font(.system(size: 11, weight: .medium)).foregroundStyle(palette.muted)
                        }
                        .buttonStyle(QuietCircleButtonStyle(diameter: 24))
                        .help("Go back to the deck's original painting")
                        .accessibilityLabel("Reset backdrop")
                    }
                    Button(action: choosePainting) {
                        HoverReader { isHovered in
                            HStack(spacing: 0) {
                                Text("Choose").textStyle(.labelSmall).foregroundStyle(palette.text)
                                Spacer(minLength: 0)
                                PaintingView(painting: deck.painting)
                                    .frame(width: Self.swatchSize.width, height: Self.swatchSize.height)
                                    .clipShape(.capsule)
                                    .overlay(Capsule().strokeBorder(Color.ink.opacity(0.15)))
                            }
                            .padding(.leading, Spacing.md)
                            // Starts level with the hex fields below.
                            .frame(width: Self.hexWidth + Spacing.xs + Self.swatchSize.width)
                            .background(palette.fontButton(isActive: false, isHovered: isHovered), in: .capsule)
                            .contentShape(.capsule)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Choose a painting for this deck")
                    .accessibilityLabel("Choose backdrop")
                }
            }
            colorRow("Flashcard", palette.card.card, \.card)
            colorRow("Font", palette.card.font, \.font)
            colorRow("Blank canvas", palette.card.canvas, \.canvas)
        }
    }

    private func colorRow(_ label: String, _ value: RGB, _ keyPath: WritableKeyPath<CardStyle, RGB?>) -> some View {
        let binding = Binding { value } set: { newValue in
            // Colour wells echo the value they're given. Only a real change becomes a custom colour.
            guard newValue.hex != value.hex else { return }
            var style = card.style
            style[keyPath: keyPath] = newValue
            store.setStyle(style, for: card.id)
        }
        return row(label) {
            HStack(spacing: Spacing.xs) {
                HexField(label: label, card: card.id, color: binding, palette: palette)
                ColorSwatch(color: binding)
                    // Half transparent, a colour well shows the black and white it draws behind its colour.
                    .opacity(isFading ? 0 : 1)
                    .transaction(value: isFading) { $0.animation = nil }
                    .background(value.color(), in: .capsule)
                    .frame(width: Self.swatchSize.width, height: Self.swatchSize.height)
                    .accessibilityLabel("\(label) color")
            }
        }
    }

    private var fonts: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            sectionTitle("Font")
            HStack(spacing: Spacing.xs) {
                ForEach(Typeface.allCases) { option in
                    let isActive = option == typeface
                    Button { setTypeface(option) } label: {
                        HoverReader { isHovered in
                            Text(option.label)
                                .textStyle(.labelSmall.face(option))
                                .foregroundStyle(palette.text)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .frame(height: 28)
                                .background(palette.fontButton(isActive: isActive, isHovered: isHovered), in: .capsule)
                                .overlay(Capsule().strokeBorder(palette.fontButtonBorder(isActive: isActive)))
                                .contentShape(.capsule)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isActive ? .isSelected : [])
                }
            }
        }
    }

    private func setTypeface(_ typeface: Typeface) {
        var style = card.style
        style.typeface = typeface == .cardDefault ? nil : typeface
        store.setStyle(style, for: card.id)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .textStyle(.section)
            .textCase(.uppercase)
            .foregroundStyle(palette.text.opacity(0.8))
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(label).textStyle(.body).foregroundStyle(palette.text)
            Spacer()
            control()
        }
    }
}

/// A hex value that applies as soon as it's valid, and snaps back if left invalid.
private struct HexField: View {
    let label: String
    let card: Card.ID
    @Binding var color: RGB
    let palette: StudyPalette

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("\(label) hex value", text: $text)
            .textFieldStyle(.plain)
            .labelsHidden()
            .font(Font(TextStyle(face: .mono, size: 11, weight: .medium, lineHeight: 14).nsFont))
            .foregroundStyle(palette.text)
            .multilineTextAlignment(.center)
            .focused($isFocused)
            .frame(width: InspectorPanel.hexWidth, height: 32)
            .background(palette.field, in: .rect(cornerRadius: Radius.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.field).strokeBorder(isFocused ? palette.text : palette.fieldBorder))
            .onAppear { text = color.hex }
            // Half-typed text doesn't carry over to a new card.
            .onChange(of: card) { text = color.hex; isFocused = false }
            .onChange(of: text) { _, value in
                // Three digits could be the start of six, so wait for return.
                if isFocused, value.filter(\.isHexDigit).count == 6, let parsed = RGB(hex: value) { color = parsed }
            }
            .onChange(of: color) { _, value in
                if !isFocused { text = value.hex }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused { commit() }
            }
            .onSubmit(commit)
            // Closing the panel counts as leaving the field.
            .onDisappear(perform: commit)
    }

    private func commit() {
        if let parsed = RGB(hex: text) { color = parsed }
        text = (RGB(hex: text) ?? color).hex
    }
}

/// The system colour well, drawn as a plain swatch.
private struct ColorSwatch: NSViewRepresentable {
    @Binding var color: RGB

    func makeNSView(context: Context) -> NSColorWell {
        let well = NSColorWell(style: .minimal)
        well.supportsAlpha = false
        well.target = context.coordinator
        well.action = #selector(Coordinator.colorChanged)
        return well
    }

    func updateNSView(_ well: NSColorWell, context: Context) {
        context.coordinator.color = $color
        if RGB(well.color)?.hex != color.hex { well.color = color.nsColor }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSColorWell, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 44, height: proposal.height ?? 28)
    }

    func makeCoordinator() -> Coordinator { Coordinator(color: $color) }

    final class Coordinator: NSObject {
        var color: Binding<RGB>

        init(color: Binding<RGB>) { self.color = color }

        @objc func colorChanged(_ well: NSColorWell) {
            if let value = RGB(well.color) { color.wrappedValue = value }
        }
    }
}
