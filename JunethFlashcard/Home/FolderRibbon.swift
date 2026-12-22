import SwiftUI

/// Worn kraft paper with stitched edges and small folds where it wraps behind the card.
struct FolderRibbon: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        Canvas { context, size in
            paint(in: &context, size: size, isDark: isDark)
        }
        .background(gradient(isDark: isDark))
        .background(isDark ? RGB(0x382C25).color(0.94) : RGB(0xEBDFCE).color(0.92))
        .overlay(alignment: .top) { stitch(isDark: isDark) }
        .overlay(alignment: .bottom) { stitch(isDark: isDark) }
        .shadow(color: isDark ? .black.opacity(0.4) : RGB(0x3A291E).color(0.14), radius: 3, y: 2)
        .overlay(alignment: .bottomLeading) { fold(isLeading: true, isDark: isDark) }
        .overlay(alignment: .bottomTrailing) { fold(isLeading: false, isDark: isDark) }
        .accessibilityHidden(true)
    }

    private func gradient(isDark: Bool) -> LinearGradient {
        let colors = isDark
            ? [RGB(0x2C221C).color(0.78), RGB(0x42342B).color(0.72), RGB(0x2C221C).color(0.78)]
            : [RGB(0xD6C4AE).color(0.55), RGB(0xF2E8DA).color(0.72), RGB(0xD2BFA8).color(0.58)]
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }

    private func stitch(isDark: Bool) -> some View {
        Line()
            .stroke(isDark ? RGB(0xD8C3AC).color(0.24) : RGB(0x7A5D48).color(0.34), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .frame(height: 1)
    }

    private func fold(isLeading: Bool, isDark: Bool) -> some View {
        Fold(isLeading: isLeading)
            .fill(isDark ? RGB(0x140E0B).color(0.75) : RGB(0x5E4432).color(0.42))
            .frame(width: 5, height: 5)
            .offset(y: 5)
    }

    /// The stains and ring marks, drawn on a 360 by 76 grid scaled to cover.
    private func paint(in context: inout GraphicsContext, size: CGSize, isDark: Bool) {
        let scale = max(size.width / 360, size.height / 76)
        context.translateBy(x: (size.width - 360 * scale) / 2, y: (size.height - 76 * scale) / 2)
        context.scaleBy(x: scale, y: scale)

        let stain = isDark ? RGB(0xD8C3AC) : RGB(0x4A372D)
        let wash = isDark ? RGB(0xC4A88B) : RGB(0x9C7E63)
        context.fill(polygon([(0, 0), (68, 0), (54, 14), (62, 28), (44, 44), (58, 60), (48, 76), (0, 76)]), with: .color(stain.color(0.14)))
        context.fill(polygon([(360, 0), (292, 0), (304, 16), (288, 32), (308, 50), (294, 64), (302, 76), (360, 76)]), with: .color(stain.color(0.15)))

        if !isDark {
            var lower = Path()
            lower.move(to: CGPoint(x: 38, y: 56))
            lower.addQuadCurve(to: CGPoint(x: 104, y: 58), control: CGPoint(x: 72, y: 42))
            lower.addLine(to: CGPoint(x: 98, y: 76))
            lower.addLine(to: CGPoint(x: 32, y: 76))
            context.fill(lower, with: .color(wash.color(0.22)))

            var upper = Path()
            upper.move(to: CGPoint(x: 248, y: 0))
            upper.addLine(to: CGPoint(x: 312, y: 0))
            upper.addLine(to: CGPoint(x: 296, y: 22))
            upper.addQuadCurve(to: CGPoint(x: 258, y: 14), control: CGPoint(x: 274, y: 28))
            context.fill(upper, with: .color(wash.color(0.20)))
        }

        context.stroke(ring(x: 316, y: 46, radius: 22), with: .color(stain.color(0.14)), style: StrokeStyle(lineWidth: 2.2, dash: [58, 8, 18, 6]))
        context.stroke(ring(x: 46, y: 22, radius: 16), with: .color(stain.color(0.11)), style: StrokeStyle(lineWidth: 1.8, dash: [40, 10, 12, 8]))
    }

    private func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }

    private func ring(x: CGFloat, y: CGFloat, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }

    private struct Fold: Shape {
        let isLeading: Bool

        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: isLeading ? rect.maxX : rect.minX, y: rect.maxY))
            path.closeSubpath()
            return path
        }
    }
}
