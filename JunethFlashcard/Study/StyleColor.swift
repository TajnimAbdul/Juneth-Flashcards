import SwiftUI

/// The colours of a deck that the learner can change.
enum StyleColor: CaseIterable, Identifiable {
    case card, font, canvas

    var id: Self { self }

    var label: String {
        switch self {
        case .card: "Flashcard"
        case .font: "Font"
        case .canvas: "Blank canvas"
        }
    }

    var pickerTitle: String {
        switch self {
        case .card: "Flashcard Color"
        case .font: "Font Color"
        case .canvas: "Canvas Color"
        }
    }

    var keyPath: WritableKeyPath<CardStyle, RGB?> {
        switch self {
        case .card: \.card
        case .font: \.font
        case .canvas: \.canvas
        }
    }

    func value(in palette: CardPalette) -> RGB {
        switch self {
        case .card: palette.card
        case .font: palette.font
        case .canvas: palette.canvas
        }
    }

    func standard(_ scheme: ColorScheme) -> RGB {
        let defaults = CardPalette.defaults(scheme)
        return switch self {
        case .card: defaults.card
        case .font: defaults.font
        case .canvas: defaults.canvas
        }
    }

    /// Ready-made choices. Text on a light card gets deep inks, as the pastels would be too faint to read.
    func presets(on card: RGB) -> [ColorPreset] {
        ColorPreset.neutrals + (self == .font && card.luminance > 0.45 ? ColorPreset.inks : ColorPreset.pastels)
    }
}

struct ColorPreset: Identifiable {
    let name: String
    let color: RGB

    var id: String { name }

    init(_ name: String, _ hex: UInt32) {
        self.name = name
        color = RGB(hex)
    }

    static let neutrals = [ColorPreset("White", 0xFFFFFF), ColorPreset("Black", 0x222222)]
    static let pastels = [
        ColorPreset("Lavender", 0xF5E8FD), ColorPreset("Periwinkle", 0xDEE8FC), ColorPreset("Sky", 0xD6F7FD),
        ColorPreset("Mint", 0xD3FAF1), ColorPreset("Green", 0xD9F9E6), ColorPreset("Yellow", 0xFDF6C6),
        ColorPreset("Coral", 0xFCE1E0), ColorPreset("Pink", 0xF8E6F0)
    ]
    static let inks = [
        ColorPreset("Plum", 0x5B2A86), ColorPreset("Navy", 0x1F3F8F), ColorPreset("Ocean", 0x1F4A5F),
        ColorPreset("Teal", 0x0F5C50), ColorPreset("Forest", 0x1E5B34), ColorPreset("Olive", 0x6B4E00),
        ColorPreset("Brick", 0x8C2420), ColorPreset("Berry", 0x8A2A5E)
    ]
}

/// The learner's own swatches, kept in the user defaults and shared by every deck.
nonisolated struct SavedColors: RawRepresentable, Equatable {
    static let storageKey = "savedColors"
    static let standard = SavedColors([RGB(0x6155F5), RGB(0x3A87FB), RGB(0x55BFCF), RGB(0x64C466), RGB(0xEE4259)])

    private(set) var colors: [RGB]

    init(_ colors: [RGB]) { self.colors = colors }

    init?(rawValue: String) {
        colors = rawValue.split(separator: ",").compactMap { RGB(hex: String($0)) }
    }

    var rawValue: String { colors.map(\.hex).joined(separator: ",") }

    func contains(_ color: RGB) -> Bool { colors.contains { $0.hex == color.hex } }

    mutating func add(_ color: RGB) {
        if !contains(color) { colors.append(color) }
    }

    mutating func remove(_ color: RGB) { colors.removeAll { $0.hex == color.hex } }
}
