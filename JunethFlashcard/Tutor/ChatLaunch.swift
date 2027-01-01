import SwiftUI

/// A message on its way out of the box it was written in, to its place in the chat. It starts as the box, stretches as its
/// top gets away first, and springs into its bubble. What was said before is pushed up by it.
nonisolated struct ChatLaunch: Equatable {
    let message: TutorChat.Message.ID
    /// How many were sent before it while the chat was open.
    let number: Int
    /// The box, in global coordinates.
    let box: CGRect
    /// Where the top of everything in the chat was, which moves up as the message is added.
    let top: CGFloat

    static let spring = Animation.spring(duration: 0.5, bounce: 0.28)
    /// Until every part has come to rest.
    static let duration = Duration.milliseconds(1400)
    /// How much later each message further up is pushed.
    static let stagger = 0.03

    private static let longestStretch: CGFloat = 70
    private static let furthestOver: CGFloat = 6
    private static let bump: CGFloat = 7

    /// How far something still is from its place.
    /// - Parameter progress: From 0 to 1, and a little over as it springs.
    static func left(of distance: CGFloat, at progress: Double) -> CGFloat {
        let left = distance * (1 - progress)
        // However far it has come, it goes only a little past its place.
        return progress <= 1 ? left : furthestOver * tanh(left / furthestOver)
    }

    /// The bubble on its way from the box. Both are in the same coordinates.
    static func bubble(from box: CGRect, to place: CGRect, at progress: Double) -> CGRect {
        let minX = place.minX + left(of: box.minX - place.minX, at: progress), maxX = place.maxX + left(of: box.maxX - place.maxX, at: progress)
        let minY = place.minY + left(of: box.minY - place.minY, at: progress), maxY = place.maxY + left(of: box.maxY - place.maxY, at: progress)
        // The bottom lets go of the box later.
        let share = min(1, max(0, progress)), lag = min(longestStretch, max(0, box.maxY - place.maxY) * share * (1 - share))
        return CGRect(x: minX, y: minY, width: max(1, maxX - minX), height: max(1, maxY + lag - minY))
    }

    /// How far a message from before is from where it ends up.
    /// - Parameters:
    ///   - distance: How far the new one pushes it.
    ///   - order: 1 for the last one before it, which gets most of the blow.
    static func push(_ distance: CGFloat, order: Int, at progress: Double) -> CGFloat {
        let share = min(1, max(0, progress))
        return left(of: max(0, distance), at: progress) - bump * 4 * share * (1 - share) / (1 + 0.5 * CGFloat(max(0, order - 1)))
    }
}

/// Where things in the chat are, in global coordinates. It changes as the chat scrolls, and nothing has to be redrawn for that.
final class ChatPlaces {
    var box = CGRect.zero
    var top: CGFloat = 0
}

/// What the learner said, in its bubble. One that was just sent comes flying out of the box.
struct LaunchedBubble: ViewModifier {
    let look: ChatLook
    /// The box it comes from, which is only asked for as it appears.
    @State private var box: CGRect?
    @State private var hasLanded: Bool

    init(look: ChatLook, launch: ChatLaunch?) {
        self.look = look
        _box = State(initialValue: launch?.box)
        _hasLanded = State(initialValue: launch == nil)
    }

    func body(content: Content) -> some View {
        content
            .modifier(Flight(progress: hasLanded ? 1 : 0, box: box))
            .background {
                GeometryReader { place in
                    let origin = place.frame(in: .global).origin
                    let shape = BubbleShape(progress: hasLanded ? 1 : 0, box: box?.offsetBy(dx: -origin.x, dy: -origin.y))
                    shape.fill(look.bubble)
                    shape.stroke(look.border)
                }
            }
            .onAppear { if !hasLanded { withAnimation(ChatLaunch.spring) { hasLanded = true } } }
    }

    /// The words, which start where they were written.
    private struct Flight: ViewModifier, Animatable {
        var progress: Double
        let box: CGRect?

        var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        func body(content: Content) -> some View {
            content.visualEffect { [progress, box] words, place in
                let frame = place.frame(in: .global)
                return words.offset(
                    x: box.map { ChatLaunch.left(of: $0.minX - frame.minX, at: progress) } ?? 0,
                    y: box.map { ChatLaunch.left(of: $0.minY + 4 - frame.minY, at: progress) } ?? 0
                )
            }
        }
    }
}

private nonisolated struct BubbleShape: Shape {
    var progress: Double
    let box: CGRect?

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // The line around it is inside its edge.
        let place = rect.insetBy(dx: 0.5, dy: 0.5)
        return RoundedRectangle(cornerRadius: 18).path(in: box.map { ChatLaunch.bubble(from: $0, to: place, at: progress) } ?? place)
    }
}

/// Everything in the chat, which a message that's sent is measured against.
nonisolated let chatSpace = "chat"

/// A message that was there before, pushed up by one that's on its way.
private struct Pushed: ViewModifier, Animatable {
    /// Goes up by 1 with each message that's sent.
    var sent: Double
    let launch: ChatLaunch?
    let order: Int

    var animatableData: Double {
        get { sent }
        set { sent = newValue }
    }

    func body(content: Content) -> some View {
        content.visualEffect { [sent, launch, order] message, place in
            guard let launch else { return message.offset(y: 0) }
            let top = place.frame(in: .global).minY - place.frame(in: .named(chatSpace)).minY
            return message.offset(y: ChatLaunch.push(launch.top - top, order: order, at: sent - Double(launch.number)))
        }
        // `sent` is what's animated. Left alone, the offset would be as well, from its first step on, and cancel that out.
        .animation(nil, value: [sent, launch.map { Double($0.number) } ?? -1])
    }
}

/// Comes up once the message that's on its way is out of the way.
private struct FadesIn: ViewModifier {
    let isLate: Bool
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .opacity(isShown || !isLate ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.2).delay(0.3)) { isShown = true } }
    }
}

extension View {
    /// - Parameter order: How many messages it's above the one that was sent, which is 0 for that one.
    func pushed(by launch: ChatLaunch?, sent: Int, order: Int) -> some View {
        modifier(Pushed(sent: Double(sent), launch: order == 0 ? nil : launch, order: order))
            .animation(ChatLaunch.spring.delay(ChatLaunch.stagger * Double(order)), value: sent)
    }

    func fadesIn(after launch: ChatLaunch?) -> some View { modifier(FadesIn(isLate: launch != nil)) }
}
