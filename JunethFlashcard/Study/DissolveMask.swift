import Accelerate
import CoreGraphics

/// The soft, uneven edge of the painting as it spreads out from the card.
///
/// Each cell has a threshold based on its distance from the card, roughened with noise.
/// A cell shows once progress passes its threshold.
///
/// This runs on every frame of a drag or slide, so it uses Accelerate: a plain loop is many times
/// slower in debug builds.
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
        let columns = (0..<width).map { column in
            let dx = (Double(column) / Double(width - 1) - center.x) * aspect
            return Float(dx * dx)
        }

        var distances: [Float] = []
        distances.reserveCapacity(width * height)
        for row in 0..<height {
            let dy = Double(row) / Double(height - 1) - center.y
            distances += vDSP.add(Float(dy * dy), columns)
        }
        distances = vForce.sqrt(distances)

        let thresholds = vDSP.clip(vDSP.add(vDSP.multiply(Float(0.84 / farthest), distances), roughness), to: 0.01...0.99)
        // From 0 to 1 across the feather on either side of the threshold, eased at both ends.
        let slope = Float(-1 / (feather * 2))
        let reveal = vDSP.clip(vDSP.add(Float((progress + feather) / (feather * 2)), vDSP.multiply(slope, thresholds)), to: 0...1)
        let eased = vDSP.evaluatePolynomial(usingCoefficients: [-2, 3, 0, 0], withVariables: reveal)
        let alpha = vDSP.floatingPointToInteger(vDSP.multiply(255, eased), integerType: UInt8.self, rounding: .towardZero)
        return image(alpha: alpha)
    }

    /// White at the given opacity. Premultiplied, so every channel holds the alpha.
    private static func image(alpha: [UInt8]) -> CGImage? {
        var alpha = alpha
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        alpha.withUnsafeMutableBytes { alpha in
            pixels.withUnsafeMutableBytes { pixels in
                var source = vImage_Buffer(data: alpha.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width)
                var destination = vImage_Buffer(data: pixels.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
                _ = vImageConvert_Planar8toARGB8888(&source, &source, &source, &source, &destination, vImage_Flags(kvImageDoNotTile))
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

    /// The part of each cell's threshold that doesn't depend on the card.
    private static let roughness: [Float] = (0..<height).flatMap { y in
        (0..<width).map { x in Float(0.08 + (layeredNoise(Double(x) * 0.08, Double(y) * 0.08) - 0.5) * 0.22) }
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
