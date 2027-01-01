import SwiftUI

/// How the home screen says hello. Another one comes up every minute.
nonisolated enum Greeting {
    /// They suit any time of day, and go before both "12 cards to review today" and "all reviews done for today".
    /// None has a comma, as one comes after it.
    static let anytime = [
        "Hello",
        "Welcome back",
        "Hey there",
        "Great to see you",
        "Howdy",
        "Look who's here",
        "Hi again",
        "Good to have you back",
        "Greetings",
        "There you are",
        "Hiya",
        "Nice to see you",
        "Ahoy",
        "Well hello",
        "Glad you're here",
        "Hey superstar",
        "Salutations",
        "You're back",
        "Hi friend",
        "Hello world",
        "Hello again",
        "Right on time",
        "Hey you",
        "Peekaboo",
        "Hey genius",
        "Fancy seeing you here",
        "Hello sunshine",
        "Good to see you",
        "Oh hello",
        "What a pleasure",
    ]

    /// Goes by the clock alone: the one for the time of day, then the others in turn, and round again.
    static func at(_ date: Date, calendar: Calendar = .current) -> String {
        let minute = Int((date.timeIntervalSinceReferenceDate / 60).rounded(.down)), count = anytime.count + 1
        let turn = (minute % count + count) % count
        return turn == 0 ? forTimeOfDay(date, calendar: calendar) : anytime[turn - 1]
    }

    private static func forTimeOfDay(_ date: Date, calendar: Calendar) -> String {
        switch calendar.component(.hour, from: date) {
        case Calendar.newDayHour..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }
}

/// The greeting and what there is to do, as one sentence. The greeting changes like a number on a counter: it rolls up out
/// of the line as the next one comes up from under it, and the rest of the sentence glides over to make room.
struct GreetingLine: View {
    let greeting: String
    let headline: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let style = TextStyle.display.face(.system)
    /// A space in the same font.
    private static let space = (" " as NSString).size(withAttributes: [.font: style.nsFont]).width + style.tracking
    /// How far the letters show outside the line, fading out.
    private static let edge: CGFloat = 8

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Self.space) {
            ZStack(alignment: Alignment(horizontal: .trailing, vertical: .firstTextBaseline)) {
                Text("\(greeting),")
                    .fixedSize()
                    .id(greeting)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .offset(y: Self.turn), removal: .offset(y: -Self.turn)))
            }
            .mask { window }
            Text(headline)
        }
        .textStyle(Self.style)
        .lineLimit(1)
        // Centred text would be drawn too far to the left here, over the greeting.
        .multilineTextAlignment(.leading)
        .foregroundStyle(Color.ink)
        .animation(Motion.rise(reduced: reduceMotion), value: greeting)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(greeting), \(headline)")
        .accessibilityAddTraits(.isHeader)
    }

    /// Far enough to be out of sight.
    private static let turn = style.lineHeight + edge + 4

    /// What the greeting is seen through. It's open to the left, as a longer one that leaves reaches out there, and ends
    /// where the rest of the sentence begins, so they're never on top of each other.
    private var window: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Self.edge)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.edge)
        }
        .padding(.vertical, -Self.edge)
        .padding(.leading, -600)
        .padding(.trailing, -Self.space / 2)
    }
}
