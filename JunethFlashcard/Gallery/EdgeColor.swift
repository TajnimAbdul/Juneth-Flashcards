import CoreGraphics

extension CGImage {
    /// For a hairline around an image: the colour of its edges, a shade lighter or darker. In that very colour, the line
    /// couldn't be seen.
    @concurrent nonisolated func hairline(aspect: CGFloat) async -> RGB? {
        guard let edge = await edgeColor(aspect: aspect) else { return nil }
        return edge.mixed(with: edge.luminance > 0.6 ? RGB(0x000000) : .white, 0.35)
    }

    /// The colour there's most of along the edges of an image, once it's been cropped to fill a frame of this shape.
    /// An average of them all would often be a grey that's nowhere in the painting.
    @concurrent nonisolated func edgeColor(aspect: CGFloat) async -> RGB? {
        // Small enough that a pixel is a patch of paint and not a brushstroke.
        let height = 48, width = Int((48 * aspect).rounded()), band = 3
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        let scale = max(CGFloat(width) / CGFloat(self.width), CGFloat(height) / CGFloat(self.height))
        let size = CGSize(width: CGFloat(self.width) * scale, height: CGFloat(self.height) * scale)
        context.interpolationQuality = .high
        context.draw(self, in: CGRect(
            x: (CGFloat(width) - size.width) / 2, y: (CGFloat(height) - size.height) / 2, width: size.width, height: size.height
        ))
        guard let data = context.data else { return nil }
        let bytes = data.assumingMemoryBound(to: UInt8.self)

        // Colours that are nearly the same count as one.
        var groups: [Int: (red: Int, green: Int, blue: Int, count: Int)] = [:]
        for y in 0..<height {
            for x in 0..<width where x < band || y < band || x >= width - band || y >= height - band {
                let pixel = bytes + (y * width + x) * 4, red = Int(pixel[0]), green = Int(pixel[1]), blue = Int(pixel[2])
                var group = groups[(red / 32) << 6 | (green / 32) << 3 | blue / 32] ?? (0, 0, 0, 0)
                group = (group.red + red, group.green + green, group.blue + blue, group.count + 1)
                groups[(red / 32) << 6 | (green / 32) << 3 | blue / 32] = group
            }
        }
        guard let most = groups.values.max(by: { $0.count < $1.count }) else { return nil }
        let total = Double(most.count) * 255
        return RGB(red: Double(most.red) / total, green: Double(most.green) / total, blue: Double(most.blue) / total)
    }
}
