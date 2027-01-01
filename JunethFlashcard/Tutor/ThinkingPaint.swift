import AppKit
import Metal
import SwiftUI

/// What's drawn while the tutor thinks, and turns into the first line of its answer. The user chose these three from demos,
/// with their speed and colours.
nonisolated enum ThinkingStyle: CaseIterable, Sendable {
    /// A small squiggle that keeps moving. It straightens into a line under the words, and slips away.
    case brushLine
    /// Three drops that bounce and stick together. They jump out and splash, and the words come from there.
    case threeDrops
    /// A drop that turns. It comes apart into beads that roll along the line, with the words behind them.
    case softDrop

    /// The user's choice. Every time below is from the demos, at their own speed.
    static let speed = 0.8

    /// The room it takes before what the tutor is doing.
    var width: CGFloat {
        switch self {
        case .brushLine: 42
        case .threeDrops: 41
        case .softDrop: 28
        }
    }
}

/// One moment of a drawing, in points from the top left of the row it's in.
nonisolated struct ThinkingPicture: Equatable {
    struct Drop: Equatable {
        var x: CGFloat
        var y: CGFloat
        var width: CGFloat
        var height: CGFloat
    }

    struct Line: Equatable {
        var back: CGFloat
        var front: CGFloat
        var y: CGFloat
        /// How high its waves are, and how far they've moved.
        var wave: CGFloat
        var phase: CGFloat
        /// How far the shades have moved along it.
        var shade: CGFloat
        var opacity: CGFloat = 1
    }

    /// At most 4. Those that touch run together.
    var drops: [Drop] = []
    var line: Line?

    static func smooth(_ share: Double) -> CGFloat {
        let share = min(1, max(0, share))
        return CGFloat(share * share * (3 - 2 * share))
    }

    private static func slowing(_ share: Double) -> CGFloat { CGFloat(1 - pow(1 - min(1, max(0, share)), 3)) }

    private static func mix(_ from: CGFloat, _ to: CGFloat, _ share: CGFloat) -> CGFloat { from + (to - from) * share }

    private static let lineLength: CGFloat = 40

    /// - Parameters:
    ///   - time: How long the tutor has been thinking.
    ///   - age: How long it has been on screen, as it grows at first.
    static func thinking(_ style: ThinkingStyle, at time: Double, age: Double) -> ThinkingPicture {
        let middle = ThinkingMark.height / 2
        switch style {
        case .brushLine:
            return ThinkingPicture(line: Line(back: 0, front: lineLength * slowing(age / 0.5), y: middle, wave: 5, phase: CGFloat(time * 6), shade: CGFloat(time * 0.9)))
        case .threeDrops:
            return ThinkingPicture(drops: (0..<3).map { drop in
                let hop = hop(drop, at: time), size = 5.2 * smooth((age - Double(drop) * 0.1) / 0.3), squash: CGFloat = hop < 0.05 ? 0.12 : 0
                return Drop(x: dropPlace(drop), y: middle + 4 - hop * 9, width: size * (1 + squash), height: size * (1 - squash + 0.1 * hop))
            })
        case .softDrop:
            let size = 8.5 * smooth(age / 0.35)
            return ThinkingPicture(drops: (0..<4).map { bead in
                let turn = time * 2.2 + Double(bead) * .pi / 2
                return Drop(x: 13 + CGFloat(cos(turn)) * 4.6, y: middle + CGFloat(sin(turn)) * 4.6, width: size, height: size)
            })
        }
    }

    private static func dropPlace(_ drop: Int) -> CGFloat { 7 + CGFloat(drop) * 13.5 }
    private static func hop(_ drop: Int, at time: Double) -> CGFloat { CGFloat(max(0, sin(time * 5 - Double(drop) * 0.75))) }
    /// Where a bead of the soft drop is along the line.
    static func beadPlace(_ bead: Int, at time: Double, width: CGFloat) -> CGFloat { 13 + (width - 8) * smooth((time - Double(bead) * 0.07) / 0.75) }

    /// How it becomes the answer. `nil` once there's nothing left of it.
    /// - Parameters:
    ///   - time: Since the first words came.
    ///   - thought: How long the tutor had been thinking by then.
    ///   - line: The first line of the answer.
    static func answering(_ style: ThinkingStyle, at time: Double, thought: Double, line: CGRect) -> ThinkingPicture? {
        let start = ThinkingMark.height / 2, middle = mix(start, line.height > 0 ? line.midY : start, smooth(time / 0.25)), width = line.width
        switch style {
        case .brushLine:
            guard time < 1.15 else { return nil }
            let calm = smooth(time / 0.35)
            return ThinkingPicture(line: Line(
                back: width * smooth((time - 0.5) / 0.6), front: mix(lineLength, width, slowing(time / 0.6)), y: mix(start, max(line.maxY - 1.5, start), calm), wave: 5 * (1 - calm),
                phase: CGFloat((thought + time) * 6), shade: CGFloat(thought * 0.9), opacity: 1 - smooth((time - 0.95) / 0.2)
            ))
        case .threeDrops:
            guard time < 0.9 else { return nil }
            return ThinkingPicture(drops: (0..<3).map { drop in
                let late = time - Double(drop) * 0.06, flown = CGFloat(min(1, max(0, late / 0.42))), splash = CGFloat(min(1, max(0, (late - 0.42) / 0.35)))
                // As it was on the ground or in the air, until it takes off.
                let before = thinking(style, at: thought, age: 9).drops[drop], round = min(1, flown * 4)
                return Drop(
                    x: mix(dropPlace(drop), width * CGFloat(drop * 2 + 1) / 6, flown), y: middle + 4 - hop(drop, at: thought) * 9 * (1 - flown) - sin(.pi * flown) * 26,
                    width: mix(before.width, 5.2, round) * (1 + splash * 5), height: mix(before.height, 5.2, round) * (1 - smooth(Double(splash)))
                )
            })
        case .softDrop:
            guard time < 1 else { return nil }
            let left = 1 - smooth((time - 0.5) / 0.5), apart = smooth(time / 0.25)
            return ThinkingPicture(drops: (0..<4).map { bead in
                let turn = (thought + time) * 2.2 + Double(bead) * .pi / 2, size = 8.5 * left * (1 - 0.12 * CGFloat(bead) * apart)
                return Drop(
                    x: beadPlace(bead, at: time, width: width) + CGFloat(cos(turn)) * 4.6 * (1 - apart),
                    y: middle + mix(CGFloat(sin(turn)) * 4.6, CGFloat(sin(time * 9 + Double(bead) * 1.6)) * 3 * left, apart), width: size, height: size
                )
            })
        }
    }
}

/// The styles of a chat's answers. Each answer has one at random, but never the same as the one before.
final class ThinkingStyles {
    struct Chosen {
        let style: ThinkingStyle
        let start: Double
    }

    private var chosen: [TutorChat.Message.ID?: Chosen] = [:]
    private var last: ThinkingStyle?

    /// - Parameter message: The message that's being answered.
    func style(for message: TutorChat.Message.ID?) -> Chosen {
        if let known = chosen[message] { return known }
        let new = Chosen(style: ThinkingStyle.allCases.filter { $0 != last }.randomElement() ?? .brushLine, start: CACurrentMediaTime())
        (chosen[message], last) = (new, new.style)
        return new
    }
}

/// How the drawing becomes the first line of the answer, and brings out its letters. It goes on from the answer that's being written
/// to the one that stays.
final class PaintSpread {
    let style: ThinkingStyle
    private let start: Double
    private let thought: Double
    /// The shades its letters have at first.
    let colors: [NSColor]
    /// The first line, from the top left of the text. Its width follows it as it gets longer.
    private(set) var line = CGRect(x: 0, y: 0, width: PaintSpread.least, height: 0)
    private var last: Double?

    private static let least: CGFloat = 70
    /// Until all the letters are as they should be, in seconds.
    static let duration = 1.8 / ThinkingStyle.speed

    init(_ chosen: ThinkingStyles.Chosen, start: Double, colors: [NSColor]) {
        (style, self.start, self.colors) = (chosen.style, start, colors)
        thought = (start - chosen.start) * ThinkingStyle.speed
    }

    private func time(at now: Double) -> Double { (now - start) * ThinkingStyle.speed }

    /// - Parameter room: How wide the line may still get, while it's being written.
    func follow(_ line: CGRect, room: CGFloat?, at now: Double) {
        let wanted = max(line.width, room.map { $0 * 0.9 } ?? min(Self.least, line.width)), passed = last.map { max(0, now - $0) } ?? 1
        last = now
        self.line = CGRect(x: 0, y: line.minY, width: self.line.width + (wanted - self.line.width) * CGFloat(1 - exp(-14 * passed)), height: line.height)
    }

    func picture(at now: Double) -> ThinkingPicture? { .answering(style, at: time(at: now), thought: thought, line: line) }

    func isOver(at now: Double) -> Bool { now - start >= Self.duration }

    /// The letters hop once most of them are there.
    func isReadyToHop(at now: Double) -> Bool { time(at: now) > 0.6 }

    struct Letter: Equatable {
        var opacity: CGFloat = 1
        /// How much of its shade it still has.
        var tint: CGFloat = 0
        /// Up is less than 0.
        var y: CGFloat = 0
    }

    /// How a letter of the first line looks.
    /// - Parameter x: The middle of its place on the line.
    func letter(at x: CGFloat, now: Double) -> Letter {
        let time = time(at: now), width = max(1, line.width), share = Double(min(1, x / width))
        func smooth(_ share: Double) -> CGFloat { ThinkingPicture.smooth(share) }
        switch style {
        case .brushLine:
            let front = ThinkingPicture.answering(style, at: min(time, 1.1), thought: thought, line: line)?.line?.front ?? width
            let reached = smooth(Double((front - x) / 50) + 0.1), anyway = smooth((time - 0.5) / 0.3)
            return Letter(opacity: max(reached, anyway) * smooth(time / 0.25), tint: 1 - smooth((time - 0.15 - share * 0.5) / 0.8))
        case .threeDrops:
            // From the nearest splash on, and the drops don't all land at once.
            let late = (0..<3).map { drop -> Double in
                let place = Double(drop * 2 + 1) / 6
                return abs(share - place) * 1.65 + Double(drop) * 0.06
            }.min() ?? 0
            let come = (time - 0.42 - late) / 0.22, lift = sin(.pi * min(1, max(0, come)))
            return Letter(opacity: smooth(come), tint: 1 - smooth((time - 0.52 - late) / 0.8), y: -4 * CGFloat(lift))
        case .softDrop:
            guard time > 0 else { return Letter(opacity: 0, tint: 1, y: 5) }
            let passed = Double((ThinkingPicture.beadPlace(3, at: time, width: width) - x) / 46) + 0.2, come = smooth(max(passed, (time - 0.75) / 0.3))
            return Letter(opacity: come, tint: 1 - smooth((time - 0.2 - share * 0.6) / 0.85), y: 5 * (1 - come))
        }
    }

    /// The shade at a place on the line, where one runs into the next.
    func color(at x: CGFloat) -> NSColor? {
        guard !colors.isEmpty else { return nil }
        let place = max(0, x) / 48, index = Int(place)
        return colors[index % colors.count].blended(withFraction: place - CGFloat(index), of: colors[(index + 1) % colors.count])
    }

    /// How much of the lines under the first one shows.
    func others(at now: Double) -> CGFloat { ThinkingPicture.smooth((time(at: now) - 0.45) / 0.45) }
}

extension ChatLook {
    /// The colour of the words, in shades, as the user chose.
    var shades: [RGB] { [0, 0.42, 0.14, 0.28].map { ink.mixed(with: sheet, $0) } }
}

/// What shows that the tutor is at work.
struct ThinkingMark: View {
    let look: ChatLook
    let chosen: ThinkingStyles.Chosen
    let activity: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var born = CACurrentMediaTime()

    /// As high as a line of the answer, or what's above would move as that comes. What's drawn can reach out of it.
    static let height: CGFloat = 20

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Color.clear
                .frame(width: chosen.style.width, height: Self.height)
                .background {
                    PaintLayer(colors: look.shades, isStill: reduceMotion) { [chosen, born, reduceMotion] now in
                        let speed = ThinkingStyle.speed
                        return reduceMotion ? .thinking(chosen.style, at: 1, age: 9) : .thinking(chosen.style, at: (now - chosen.start) * speed, age: (now - born) * speed)
                    }
                    .padding(-PaintLayer.margin)
                }
            if let activity { Text(activity).textStyle(.bodySmall.face(look.typeface)).foregroundStyle(look.muted) }
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(activity ?? "The tutor is thinking")
    }
}

extension View {
    /// Draws what the tutor was thinking with over the first line of its answer.
    func painted(by spread: PaintSpread?, _ colors: [RGB]) -> some View {
        overlay(alignment: .topLeading) {
            if let spread {
                PaintLayer(colors: colors) { spread.picture(at: $0) }
                    .frame(height: 40 + 2 * PaintLayer.margin)
                    .padding(.horizontal, -PaintLayer.margin)
                    .offset(y: -PaintLayer.margin)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Shows a drawing that moves, with nothing around it.
struct PaintLayer: NSViewRepresentable {
    let colors: [RGB]
    var isStill = false
    /// What's drawn at a time, or `nil` once it's gone.
    let picture: (Double) -> ThinkingPicture?

    /// The room around the row, which the drops jump into.
    static let margin: CGFloat = 36

    func makeNSView(context: Context) -> PaintView { PaintView() }
    func updateNSView(_ view: PaintView, context: Context) { (view.colors, view.picture, view.isStill) = (colors, picture, isStill) }
    static func dismantleNSView(_ view: PaintView, coordinator: ()) { view.stop() }

    final class PaintView: NSView {
        var colors: [RGB] = []
        var picture: (Double) -> ThinkingPicture? = { _ in nil }
        var isStill = false
        private let metal = CAMetalLayer()
        private var link: CADisplayLink?
        private var isCleared = false
        private var hasPicture = false

        init() {
            super.init(frame: .zero)
            metal.pixelFormat = .bgra8Unorm
            metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            metal.isOpaque = false
            layer = metal
            wantsLayer = true
            setAccessibilityElement(false)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return stop() }
            guard link == nil else { return }
            link = displayLink(target: self, selector: #selector(step))
            link?.add(to: .main, forMode: .common)
        }

        func stop() {
            link?.invalidate()
            link = nil
        }

        /// The first picture comes along with the view. A frame later, there would be nothing for a moment as the answer begins.
        override func layout() {
            super.layout()
            guard !hasPicture else { return }
            metal.presentsWithTransaction = true
            paint()
            metal.presentsWithTransaction = false
        }

        @objc private func step(_ link: CADisplayLink) { paint() }

        private func paint() {
            guard let brush = PaintBrush.shared else { return PaintBrush.prepare() }
            metal.device = brush.device
            let scale = window?.backingScaleFactor ?? 2, picture = picture(CACurrentMediaTime())
            let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
            guard size.width > 1, size.height > 1, picture != nil || !isCleared else { return }
            metal.contentsScale = scale
            if metal.drawableSize != size { metal.drawableSize = size }
            guard let drawable = metal.nextDrawable() else { return }
            if metal.presentsWithTransaction {
                brush.draw(picture, colors, scale: scale, into: drawable.texture)?.waitUntilScheduled()
                drawable.present()
            } else {
                brush.draw(picture, colors, scale: scale, into: drawable.texture, showing: drawable)
            }
            hasPicture = true
            isCleared = picture == nil
            if isStill || isCleared { stop() }
        }
    }
}

/// Draws drops that run together, and a brush line, on the graphics chip. The shader is compiled as it's first needed and not with the
/// app, as Xcode's Metal compiler is a separate download.
final class PaintBrush {
    private typealias Four = (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)

    /// The shader has the same.
    private nonisolated struct Look {
        /// The middle of each drop, and how far it reaches across and down.
        var drops: Four
        var colors: Four
        /// The back and front of the line, its height, and how high its waves are.
        var line: SIMD4<Float>
        /// How far its waves and its shades have moved, its opacity, and how thick it is.
        var brush: SIMD4<Float>
        /// Pixels in a point.
        var scale: SIMD4<Float>
    }

    private(set) static var shared: PaintBrush?
    private static var isPreparing = false

    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState

    static func prepare() {
        guard shared == nil, !isPreparing else { return }
        isPreparing = true
        Task { shared = await PaintBrush() }
    }

    init?() async {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? await device.makeLibrary(source: Self.shader, options: nil) else { return nil }
        let description = MTLRenderPipelineDescriptor()
        description.vertexFunction = library.makeFunction(name: "paintCorner")
        description.fragmentFunction = library.makeFunction(name: "paint")
        description.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let pipeline = try? await device.makeRenderPipelineState(descriptor: description) else { return nil }
        (self.device, self.queue, self.pipeline) = (device, queue, pipeline)
    }

    /// - Parameter picture: `nil` clears it.
    @discardableResult
    func draw(_ picture: ThinkingPicture?, _ colors: [RGB], scale: CGFloat, into target: any MTLTexture, showing drawable: (any CAMetalDrawable)? = nil) -> (any MTLCommandBuffer)? {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        if let picture, !colors.isEmpty {
            let margin = PaintLayer.margin
            func drop(_ index: Int) -> SIMD4<Float> {
                guard picture.drops.indices.contains(index) else { return .zero }
                let drop = picture.drops[index]
                return SIMD4(Float(drop.x + margin), Float(drop.y + margin), Float(drop.width), Float(drop.height))
            }
            func color(_ index: Int) -> SIMD4<Float> {
                let color = colors[index % colors.count]
                return SIMD4(Float(color.red), Float(color.green), Float(color.blue), 1)
            }
            let line = picture.line
            var look = Look(
                drops: (drop(0), drop(1), drop(2), drop(3)), colors: (color(0), color(1), color(2), color(3)),
                line: line.map { SIMD4(Float($0.back + margin), Float($0.front + margin), Float($0.y + margin), Float($0.wave)) } ?? .zero,
                brush: line.map { SIMD4(Float($0.phase.truncatingRemainder(dividingBy: 2 * .pi)), Float($0.shade.truncatingRemainder(dividingBy: 4)), Float($0.opacity), 3.4) } ?? .zero,
                scale: SIMD4(Float(scale), Float(margin), 0, 0)
            )
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        encoder.endEncoding()
        if let drawable { buffer.present(drawable) }
        buffer.commit()
        return buffer
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Look { float4 drops[4]; float4 colors[4]; float4 line, brush, scale; };

    vertex float4 paintCorner(uint id [[vertex_id]]) {
        return float4(id == 1 ? 3 : -1, id == 2 ? 3 : -1, 0, 1);
    }

    static float3 shade(float place, constant Look &look) {
        float whole = floor(place);
        int index = int(whole) & 3;
        return mix(look.colors[index].rgb, look.colors[(index + 1) & 3].rgb, smoothstep(0.0, 1.0, place - whole));
    }

    // The middle of the line at a place along it. Its waves die down towards its ends.
    static float middle(float x, constant Look &look) {
        float q = (x - look.line.x) / max(look.line.y - look.line.x, 0.01);
        return look.line.z + sin((x - look.scale.y) * 0.24 - look.brush.x) * look.line.w * smoothstep(0.0, 0.2, q) * smoothstep(0.0, 0.2, 1 - q);
    }

    fragment float4 paint(float4 position [[position]], constant Look &look [[buffer(0)]]) {
        float2 p = position.xy / look.scale.x;
        float3 color = 0;
        float alpha = 0;

        // Drops that are close pull towards each other.
        float pull = 0, parts = 0;
        for (int i = 0; i < 4; i++) {
            float4 drop = look.drops[i];
            if (drop.z < 0.3 || drop.w < 0.3) continue;
            float2 away = (p - drop.xy) / drop.zw;
            float near = max(0.0, 1 - dot(away, away) / 4), strength = near * near;
            pull += strength;
            parts += strength * strength;
            color += look.colors[i].rgb * strength * strength;
        }
        if (pull > 0.3) {
            color /= max(parts, 0.0001);
            float soft = max(fwidth(pull), 0.001);
            alpha = clamp((pull - 0.5625) / soft + 0.5, 0.0, 1.0);
        }

        float length_ = look.line.y - look.line.x;
        if (length_ > 0.5 && look.brush.z > 0) {
            float x = clamp(p.x, look.line.x, look.line.y), q = (x - look.line.x) / length_;
            float y = middle(x, look), slope = middle(x + 0.5, look) - middle(x - 0.5, look);
            float away = length(float2(p.x - x, (p.y - y) / sqrt(1 + slope * slope)));
            float half_ = look.brush.w / 2 * (0.35 + 0.65 * sin(M_PI_F * clamp(0.12 + q * 0.76, 0.0, 1.0)));
            alpha = clamp((half_ - away) * look.scale.x + 0.5, 0.0, 1.0) * look.brush.z;
            color = shade((x - look.scale.y) / 34 + look.brush.y, look);
        }
        return float4(color * alpha, alpha);
    }
    """
}
