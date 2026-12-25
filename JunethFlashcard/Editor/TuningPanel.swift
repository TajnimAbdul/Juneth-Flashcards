import SwiftUI

/// Sliders for the sizes, gaps and movement of the card editor, shown beside a card that's being edited. It's
/// here to settle those by eye. Once they are, the values belong in `PageTuning` and this can go.
struct TuningPanel: View {
    let palette: StudyPalette
    /// Where the panel is, in global coordinates. A click there doesn't count as leaving the card.
    @Binding var frame: CGRect

    @AppStorage("isTuningShown") private var isShown = true
    @State private var kind = Block.Kind.title
    @State private var hasCopied = false

    private static let width: CGFloat = 232

    var body: some View {
        Group {
            if isShown {
                ViewThatFits(in: .vertical) {
                    content
                    ScrollView { content }.scrollIndicators(.never)
                }
                .frame(width: Self.width)
                .clipShape(shape)
                .contentShape(shape)
                .glassEffect(.regular.tint(palette.sheet), in: shape)
                .environment(\.colorScheme, palette.sheetScheme)
            } else {
                Button { isShown = true } label: {
                    Label("Tune", systemImage: "dial.low")
                        .textStyle(.labelSmall)
                        .foregroundStyle(palette.text)
                        .padding(.horizontal, Spacing.md)
                        .frame(height: 30)
                        .glassCapsule(tint: palette.control, hoverLight: palette.hoverLight)
                }
                .buttonStyle(.plain)
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .onDisappear { frame = .zero }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.card) }

    private var content: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text("Tune").textStyle(.title).accessibilityAddTraits(.isHeader)
                Spacer()
                iconButton("arrow.counterclockwise", "Reset all values") { Tuning.shared.values = PageTuning() }
                iconButton(hasCopied ? "checkmark" : "doc.on.doc", "Copy all values", action: copy)
                iconButton("xmark", "Hide sliders") { isShown = false }
            }

            section("Text")
            Picker("Text style", selection: $kind) {
                ForEach(Block.Kind.allCases.filter { $0 != .separator }, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            .labelsHidden()
            slider("Size", text(\.size), 10...40)
            slider("Line height", text(\.lineHeight), 12...56)
            slider("Space above", text(\.above), 0...60)
            slider("Space below", text(\.below), 0...40)

            section("Details")
            slider("Bullet indent", value(\.bulletIndent), 12...48)
            slider("Bullet dot", value(\.bulletDot), 3...10, step: 0.5)
            slider("Focus bar", value(\.focusWidth), 1...8, step: 0.5)
            slider("Focus gap", value(\.focusGap), 4...28)
            slider("Focus reach", value(\.focusReach), 0...10)
            slider("Block sides", value(\.blockSides), 0...32)
            slider("Block ends", value(\.blockEnds), 0...28)
            slider("Code padding", value(\.codePadding), 4...32)
            slider("Line space", value(\.separatorSpace), 0...40)
            slider("Line shade", value(\.separatorShade), 0.02...0.6, step: 0.01, decimals: 2)

            section("Movement")
            slider("Spring", value(\.springDuration), 0.05...0.8, step: 0.01, decimals: 2)
            slider("Bounce", value(\.springBounce), 0...0.5, step: 0.05, decimals: 2)
            slider("Caret", value(\.caretGlide), 0...0.4, step: 0.01, decimals: 2)
            slider("Menu in", value(\.menuOpenFade), 0...0.4, step: 0.01, decimals: 2)
            slider("Menu out", value(\.menuCloseFade), 0...0.4, step: 0.01, decimals: 2)
            slider("Menu scale", value(\.menuOpenScale), 0.8...1, step: 0.01, decimals: 2)
            slider("Menu spring", value(\.menuSpringDuration), 0.05...0.8, step: 0.01, decimals: 2)
            slider("Menu bounce", value(\.menuSpringBounce), 0...0.8, step: 0.05, decimals: 2)
            slider("Slow motion", value(\.slowMotion), 1...10)
        }
        .foregroundStyle(palette.text)
        .padding(Spacing.md)
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .textStyle(.section)
            .textCase(.uppercase)
            .foregroundStyle(palette.text.opacity(0.8))
            .padding(.top, Spacing.xs)
            .accessibilityAddTraits(.isHeader)
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.muted)
        }
        .buttonStyle(QuietCircleButtonStyle(diameter: 24))
        .help(label)
        .accessibilityLabel(label)
    }

    private func slider(
        _ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, step: Double = 1, decimals: Int? = nil
    ) -> some View {
        let shown = value.wrappedValue.formatted(.number.precision(.fractionLength(decimals ?? (step < 1 ? 1 : 0))))
        return HStack(spacing: Spacing.sm) {
            Text(label).textStyle(.label).lineLimit(1).frame(width: 78, alignment: .leading)
            // Rounded here, as a stepped slider draws a tick for every step.
            Slider(value: Binding { value.wrappedValue } set: { value.wrappedValue = ($0 / step).rounded() * step }, in: range)
                .controlSize(.mini)
                .accessibilityLabel(label)
                .accessibilityValue(shown)
            Text(shown).textStyle(.monoTiny).foregroundStyle(palette.muted).frame(width: 28, alignment: .trailing)
        }
    }

    private func value(_ path: WritableKeyPath<PageTuning, Double>) -> Binding<Double> {
        Binding { Tuning.shared.values[keyPath: path] } set: { Tuning.shared.values[keyPath: path] = $0 }
    }

    private func text(_ path: WritableKeyPath<PageTuning.Text, Double>) -> Binding<Double> {
        value(PageTuning.keyPath(kind).appending(path: path))
    }

    private func copy() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(Tuning.shared.values) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(String(decoding: data, as: UTF8.self), forType: .string)
        hasCopied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            hasCopied = false
        }
    }
}
