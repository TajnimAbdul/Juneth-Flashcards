import SwiftUI

/// Colours, typeface and painting for the current card's deck, on a sheet of glass that floats over the stage. The
/// card's history slides in over them.
struct InspectorPanel: View {
    let card: Card
    let deck: Deck
    let palette: StudyPalette
    /// How far down from the panel's top the colour picker can reach.
    let pickerRoom: CGFloat
    /// The button that shows and hides the panel, in global coordinates.
    let toggle: CGRect
    let choosePainting: () -> Void
    /// `nil` when there's no card on the stage to delete.
    let deleteCard: (() -> Void)?
    /// For the settings, which have a slider for how much of the painting shows, in place of the card's own buttons.
    var reveal: Binding<Double>?
    let isHistoryShown: Bool
    /// The old version that's on the card.
    let preview: VersionPreview?
    /// The card and the buttons under it while an old version is shown, which count as part of the panel. In global
    /// coordinates.
    let previewFrames: [CGRect]
    let showHistory: (Bool) -> Void
    let selectVersion: (CardHistory.Entry) -> Void
    let close: () -> Void

    @Environment(LibraryStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The colour being picked.
    @State private var picking: StyleColor?
    // All in global coordinates.
    @State private var frame = CGRect.zero
    @State private var swatches: [StyleColor: CGRect] = [:]
    @State private var picker = CGRect.zero

    static let width: CGFloat = 280
    private static let swatchSize = CGSize(width: 44, height: 28)
    private static let chooseHeight: CGFloat = 35

    var body: some View {
        // As tall as its content, and scrolls only in a window too short for it.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }.scrollIndicators(.never)
        }
        .frame(width: Self.width)
        // Stays where it is, out of sight, so the panel keeps its size.
        .offset(x: isHistoryShown && !reduceMotion ? -Self.width : 0)
        .opacity(isHistoryShown && reduceMotion ? 0 : 1)
        .allowsHitTesting(!isHistoryShown)
        .accessibilityHidden(isHistoryShown)
        .overlay {
            if isHistoryShown {
                HistoryList(card: card, palette: palette, selected: preview?.version.id, select: selectVersion) { showHistory(false) }
                    .transition(reduceMotion ? .opacity : .offset(x: Self.width))
            }
        }
        .clipShape(shape)
        // Keeps drags between the controls from reaching a card underneath.
        .contentShape(shape)
        .gesture(DragGesture(minimumDistance: 0))
        .glassEffect(.regular.tint(palette.sheet), in: shape)
        .environment(\.colorScheme, palette.sheetScheme)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .overlay(alignment: .topLeading) { colorPicker }
        .onClickOutside(ignoring: [toggle] + (picking == nil ? [] : [picker]) + previewFrames, perform: close)
    }

    /// Floats beside the swatch it belongs to, over the edge of the panel.
    @ViewBuilder
    private var colorPicker: some View {
        if let picking, let swatch = swatches[picking] {
            ColorPickerPanel(target: picking, card: card.id, choice: choice(picking), palette: palette) { pick(nil) }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { picker = $0 }
                // The swatches open, switch and close it themselves.
                .onClickOutside(ignoring: Array(swatches.values)) { pick(nil) }
                .alignmentGuide(.leading) { $0.width + Spacing.sm - (swatch.minX - frame.minX) }
                .alignmentGuide(.top) { -max(0, min(swatch.minY - frame.minY, pickerRoom - $0.height)) }
                // The guides only count inside a frame as large as the panel. The overlay alone would ignore them.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .id(picking)
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
        }
    }

    private func pick(_ color: StyleColor?) {
        withAnimation(Motion.state) { picking = color }
    }

    private func choice(_ color: StyleColor) -> Binding<RGB?> {
        Binding { deck.style[keyPath: color.keyPath] } set: { newValue in
            var style = deck.style
            style[keyPath: color.keyPath] = newValue
            store.setStyle(style, forDeck: deck.id)
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.card) }

    private var content: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("Style")
                .textStyle(.title)
                .foregroundStyle(palette.text)
                .accessibilityAddTraits(.isHeader)
            sample
            colors
            divider
            fonts
            divider
            if let reveal { mastery(reveal) } else { cardButtons }
        }
        .padding(Spacing.md)
    }

    private var progress: Double { reveal?.wrappedValue ?? card.mastery.progress }

    private func mastery(_ reveal: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                sectionTitle("Mastery")
                Spacer()
                Text(progress.percentText).textStyle(.mono).foregroundStyle(palette.text)
            }
            Slider(value: reveal, in: 0...1)
                .controlSize(.small)
                .tint(palette.text)
                .accessibilityLabel("Mastery")
                .accessibilityValue(progress.percentText)
            Text(deck.painting == nil ? "Choose a backdrop, then drag this to see it come through." : "See how much of the backdrop a card reveals as you learn it.")
                .textStyle(.labelSmall)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var cardButtons: some View {
        HStack(spacing: Spacing.sm) {
            bottomButton("History", "clock.arrow.circlepath", palette.text) {
                pick(nil)
                showHistory(true)
            }
            .help("See and restore what this card used to say")
            bottomButton("Delete", "trash", palette.destructive) { deleteCard?() }
                .help("Delete the card that's showing")
                .accessibilityLabel("Delete card")
        }
    }

    private var typeface: Typeface { deck.style.typeface ?? .cardDefault }

    private var divider: some View { Rectangle().fill(palette.divider).frame(height: 1) }

    /// Plain ones go by the app's appearance, as on the stage, and not by the panel's.
    private var backdrop: some View {
        PaintingView(painting: deck.painting).environment(\.colorScheme, palette.card.isDark ? .dark : .light)
    }

    private var sample: some View {
        backdrop
            .frame(height: 112)
            .overlay {
                VStack(alignment: .leading) {
                    Text("Custom Style").textStyle(.labelSmall.face(typeface)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    Text(progress.percentText)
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
            .accessibilityLabel("Card preview, \(progress.percentText) revealed")
    }

    private var colors: some View {
        VStack(spacing: Spacing.sm) {
            HStack {
                sectionTitle("Color")
                Spacer()
                Button { store.setStyle(CardStyle(typeface: deck.style.typeface), forDeck: deck.id) } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 11, weight: .medium)).foregroundStyle(palette.muted)
                }
                .buttonStyle(QuietCircleButtonStyle(diameter: 24))
                .help("Reset colors")
                .accessibilityLabel("Reset deck colors")
            }
            row("Backdrop") {
                HStack(spacing: Spacing.xs) {
                    if deck.painting != nil {
                        Button { store.setPainting(nil, forDeck: deck.id) } label: {
                            Image(systemName: "arrow.counterclockwise").font(.system(size: 11, weight: .medium)).foregroundStyle(palette.muted)
                        }
                        .buttonStyle(QuietCircleButtonStyle(diameter: 24))
                        .help("Go back to a plain backdrop")
                        .accessibilityLabel("Reset backdrop")
                    }
                    Button(action: choosePainting) {
                        HStack(spacing: 0) {
                            Text("Choose").textStyle(.labelSmall).foregroundStyle(palette.text)
                            Spacer(minLength: 0)
                            backdrop
                                .frame(width: Self.swatchSize.width, height: Self.swatchSize.height)
                                .clipShape(.capsule)
                                .overlay(Capsule().strokeBorder(Color.ink.opacity(0.15)))
                        }
                        .padding(.leading, Spacing.md)
                        // The same gap as above and below it.
                        .padding(.trailing, (Self.chooseHeight - Self.swatchSize.height) / 2)
                        // Starts level with the hex fields below.
                        .frame(width: HexField.width + Spacing.xs + Self.swatchSize.width, height: Self.chooseHeight)
                        .lightsUp(in: .capsule, palette.hoverLight)
                        .background(palette.fontButton(isActive: false), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .help("Choose a painting for this deck")
                    .accessibilityLabel("Choose backdrop")
                }
            }
            ForEach(StyleColor.allCases) { colorRow($0) }
        }
    }

    private func colorRow(_ target: StyleColor) -> some View {
        let value = target.value(in: palette.card)
        let binding = Binding { value } set: { newValue in
            // Fields echo the value they're given. Only a real change becomes a custom colour.
            if newValue.hex != value.hex { choice(target).wrappedValue = newValue }
        }
        return row(target.label) {
            HStack(spacing: Spacing.xs) {
                HexField(label: target.label, card: card.id, color: binding, palette: palette)
                Button { pick(picking == target ? nil : target) } label: {
                    Color.clear
                        .frame(width: Self.swatchSize.width, height: Self.swatchSize.height)
                        .lightsUp(in: .capsule, palette.hoverLight)
                        .background(value.color(), in: .capsule)
                        .overlay(Capsule().strokeBorder(palette.text.opacity(picking == target ? 0.45 : 0.15)))
                }
                .buttonStyle(.plain)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { swatches[target] = $0 }
                .help("Choose a color")
                .accessibilityLabel("\(target.label) color")
                .accessibilityValue(value.hex)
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
                        Text(option.label)
                            .textStyle(.labelSmall.face(option))
                            .foregroundStyle(palette.text)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .lightsUp(in: .capsule, palette.hoverLight)
                            .background(palette.fontButton(isActive: isActive), in: .capsule)
                            .overlay(Capsule().strokeBorder(palette.fontButtonBorder(isActive: isActive)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isActive ? .isSelected : [])
                }
            }
        }
    }

    /// Both are for the card on the stage, so they can't be used when there's none.
    private func bottomButton(_ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .textStyle(.labelSmall)
                .foregroundStyle(color)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .lightsUp(in: .capsule, palette.hoverLight)
                .background(palette.fontButton(isActive: false), in: .capsule)
        }
        .buttonStyle(.plain)
        .disabled(deleteCard == nil)
        .opacity(deleteCard == nil ? 0.4 : 1)
    }

    private func setTypeface(_ typeface: Typeface) {
        var style = deck.style
        style.typeface = typeface == .cardDefault ? nil : typeface
        store.setStyle(style, forDeck: deck.id)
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
