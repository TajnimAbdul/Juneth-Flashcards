import CoreGraphics
import Foundation

/// The soft, uneven edge of the painting as it spreads out from the card.
///
/// Each cell has a threshold based on its distance from the card, roughened with noise.
/// A cell shows once progress passes its threshold.
enum DissolveMask {
    private static let width = 160
    private static let height = 108
    private static let feather = 0.14

    /// - Parameters:
    ///   - progress: How much of the painting shows, from 0 to 1.
    ///   - center: The card's centre, as a fraction of the canvas.
    ///   - aspect: The canvas's width divided by its height.
    static func image(progress: Double, center: CGPoint, aspect: Double) -> CGImage? {
        // The last stretch overshoots so the corners, whose thresholds sit near 1, fill in smoothly.
        let progress = progress + max(0, (progress - 0.9) / 0.1) * feather
        let farthest = max(0.001, hypot(0.5 * aspect, 0.5))
        let columns = (0..<width).map { (Double($0) / Double(width - 1) - center.x) * aspect }

        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBufferPointer { pixels in
            noise.withUnsafeBufferPointer { noise in
                for y in 0..<height {
                    let dy = Double(y) / Double(height - 1) - center.y
                    for x in 0..<width {
                        let cell = y * width + x
                        let distance = hypot(columns[x], dy) / farthest
                        let threshold = min(0.99, max(0.01, distance * 0.84 + 0.08 + noise[cell] * 0.22))
                        let t = min(1, max(0, (progress - threshold + feather) / (feather * 2)))
                        let alpha = UInt8(t * t * (3 - 2 * t) * 255)
                        for channel in 0..<4 { pixels[cell * 4 + channel] = alpha }
                    }
                }
            }
        }

        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width, height: height,
            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    // MARK: Noise

    private static let noise: [Double] = (0..<height).flatMap { y in
        (0..<width).map { x in layeredNoise(Double(x) * 0.08, Double(y) * 0.08) - 0.5 }
    }

    private static func layeredNoise(_ x: Double, _ y: Double) -> Double {
        smoothNoise(x, y) * 0.6 + smoothNoise(x * 2.1, y * 2.1) * 0.28 + smoothNoise(x * 4.3, y * 4.3) * 0.12
    }

    private static func smoothNoise(_ x: Double, _ y: Double) -> Double {
        let (column, row) = (floor(x), floor(y))
        let (fx, fy) = (x - column, y - row)
        let ux = fx * fx * (3 - 2 * fx)
        let uy = fy * fy * (3 - 2 * fy)
        let top = random(column, row) * (1 - ux) + random(column + 1, row) * ux
        let bottom = random(column, row + 1) * (1 - ux) + random(column + 1, row + 1) * ux
        return top * (1 - uy) + bottom * uy
    }

    private static func random(_ x: Double, _ y: Double) -> Double {
        let value = sin(x * 127.1 + y * 311.7) * 43758.5453123
        return value - floor(value)
    }
}
