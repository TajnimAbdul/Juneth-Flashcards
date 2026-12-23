import Foundation

/// A colour as hue, saturation and brightness, each from 0 to 1.
nonisolated struct HSB: Hashable, Sendable {
    var hue: Double
    var saturation: Double
    var brightness: Double

    init(hue: Double, saturation: Double, brightness: Double) {
        self.hue = hue
        self.saturation = saturation
        self.brightness = brightness
    }

    /// Greys have no hue and black has no saturation, so those are taken from `previous`. Without that, a slider
    /// dragged through black would come back as a different colour.
    init(_ rgb: RGB, keeping previous: HSB? = nil) {
        let high = max(rgb.red, rgb.green, rgb.blue)
        let range = high - min(rgb.red, rgb.green, rgb.blue)
        brightness = high
        saturation = high > 0 ? range / high : previous?.saturation ?? 0
        guard range > 0 else {
            hue = previous?.hue ?? 0
            return
        }
        let sixths = switch high {
        case rgb.red: (rgb.green - rgb.blue) / range
        case rgb.green: (rgb.blue - rgb.red) / range + 2
        default: (rgb.red - rgb.green) / range + 4
        }
        hue = (sixths < 0 ? sixths + 6 : sixths) / 6
    }

    var rgb: RGB {
        func channel(_ offset: Double) -> Double {
            let position = (offset + hue * 6).truncatingRemainder(dividingBy: 6)
            return brightness * (1 - saturation * max(0, min(position, 4 - position, 1)))
        }
        return RGB(red: channel(5), green: channel(3), blue: channel(1))
    }
}
