import SwiftUI
import Testing
@testable import JunethFlashcard

@MainActor
struct ColorTests {
    @Test(arguments: ["#A6AFB0", "#000000", "#FFFFFF", "#FF0000", "#00FF00", "#0000FF", "#FF00AA", "#1F4A5F", "#FDF6C6"])
    func hsbKeepsTheColor(hex: String) throws {
        let color = try #require(RGB(hex: hex))
        #expect(HSB(color).rgb.hex == hex)
    }

    @Test func readsHueSaturationAndBrightness() {
        let color = HSB(RGB(0xA6AFB0))
        #expect(Int((color.hue * 360).rounded()) == 186)
        #expect(Int((color.saturation * 100).rounded()) == 6)
        #expect(Int((color.brightness * 100).rounded()) == 69)
    }

    @Test func fullHueIsRedAgain() {
        #expect(HSB(hue: 1, saturation: 1, brightness: 1).rgb.hex == "#FF0000")
    }

    @Test func greysAndBlackKeepWhatTheyCannotHold() {
        let teal = HSB(hue: 0.5, saturation: 0.8, brightness: 0.6)
        #expect(HSB(RGB(0x808080), keeping: teal).hue == 0.5)
        #expect(HSB(RGB(0x000000), keeping: teal) == HSB(hue: 0.5, saturation: 0.8, brightness: 0))
    }

    @Test(arguments: [RGB(0xFFFFFF), RGB(0x1C1C1E), RGB(0xFDF6C6), RGB(0x222222)])
    func fontPresetsAreReadable(on card: RGB) {
        // White and black are always offered. The rest suit the card.
        for preset in StyleColor.font.presets(on: card).dropFirst(ColorPreset.neutrals.count) {
            #expect(abs(preset.color.luminance - card.luminance) > 0.4, "\(preset.name) on \(card.hex)")
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func automaticFontSuitsTheCard(scheme: ColorScheme) {
        #expect(CardPalette(CardStyle(), scheme).font == CardPalette.defaults(scheme).font)
        #expect(CardPalette(CardStyle(card: RGB(0xDEE8FC)), scheme).font == CardPalette.defaults(.light).font)
        #expect(CardPalette(CardStyle(card: RGB(0x222222)), scheme).font == CardPalette.defaults(.dark).font)
        #expect(CardPalette(CardStyle(card: RGB(0x222222), font: RGB(0x1F4A5F)), scheme).font == RGB(0x1F4A5F))
    }

    @Test(arguments: [0xFFFFFF, 0x1C1C1E, 0xB17D55, 0xDEE8FC] as [UInt32])
    func separatorsAreDarkerThanTheCard(card: UInt32) {
        let separator = CardPalette(CardStyle(card: RGB(card)), .light).separator(shade: 0.2)
        #expect(separator.luminance < RGB(card).luminance - 0.08)
    }

    @Test func aBlackCardGetsALighterSeparator() {
        #expect(CardPalette(CardStyle(card: RGB(0x000000)), .dark).separator(shade: 0.2).luminance > 0.1)
    }

    @Test func deleteIsRedUnlessTheCardIsToo() {
        func palette(_ card: UInt32) -> StudyPalette { StudyPalette(card: CardPalette(CardStyle(card: RGB(card)), .light)) }
        #expect(palette(0xDEE8FC).destructive != palette(0xDEE8FC).text)
        #expect(palette(0x222222).destructive != palette(0x222222).text)
        #expect(palette(0xC03030).destructive == palette(0xC03030).text)
    }

    /// Ten, so that with Automatic and Custom they fill two rows of six.
    @Test(arguments: StyleColor.allCases)
    func presetsFillTheGrid(target: StyleColor) {
        for card in [RGB.white, RGB(0x222222)] {
            let presets = target.presets(on: card)
            #expect(presets.count == 10)
            #expect(Set(presets.map(\.color.hex)).count == 10)
        }
    }

    @Test func savedColorsSurviveStorage() {
        var saved = SavedColors([RGB(0xFFAA00)])
        saved.add(RGB(0x1F4A5F))
        saved.add(RGB(0xFFAA00))
        #expect(saved.rawValue == "#FFAA00,#1F4A5F")
        saved.remove(RGB(0xFFAA00))
        #expect(SavedColors(rawValue: saved.rawValue) == saved)
        #expect(SavedColors(rawValue: "") == SavedColors([]))
    }
}
