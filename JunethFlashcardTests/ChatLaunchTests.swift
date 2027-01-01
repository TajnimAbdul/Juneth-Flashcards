import SwiftUI
import Testing
@testable import JunethFlashcard

struct ChatLaunchTests {
    private let box = CGRect(x: 760, y: 780, width: 516, height: 88), place = CGRect(x: 1000, y: 120, width: 270, height: 38)

    @Test func itGoesFromTheBoxToItsPlace() {
        #expect(ChatLaunch.bubble(from: box, to: place, at: 0) == box)
        #expect(ChatLaunch.bubble(from: box, to: place, at: 1) == place)
        #expect(ChatLaunch.left(of: 300, at: 0) == 300 && ChatLaunch.left(of: 300, at: 1) == 0)
        #expect(ChatLaunch.push(54, order: 1, at: 0) == 54 && ChatLaunch.push(54, order: 1, at: 1) == 0)
    }

    /// Its top is ahead of its bottom, so it's longer on the way than at either end.
    @Test func itStretchesOnTheWay() {
        for progress in stride(from: 0.2, through: 0.8, by: 0.1) {
            let bubble = ChatLaunch.bubble(from: box, to: place, at: progress)
            #expect(bubble.height > box.height + (place.height - box.height) * progress + 20, "\(progress)")
        }
    }

    /// From far down, a spring would otherwise carry it out of the chat.
    @Test func itGoesOnlyALittlePastItsPlace() {
        for progress in stride(from: 1.0, through: 1.4, by: 0.02) {
            let bubble = ChatLaunch.bubble(from: box, to: place, at: progress)
            #expect(place.minY - bubble.minY <= 9 && bubble.minY <= place.minY && bubble.width > place.width - 20 && bubble.height > 20)
            #expect(abs(ChatLaunch.push(400, order: 1, at: progress)) <= 9)
        }
    }

    @Test func theLastMessageGetsMostOfTheBlow() {
        let pushes = (1...6).map { ChatLaunch.push(0, order: $0, at: 0.5) }
        #expect(pushes == pushes.sorted() && pushes[0] == -7 && pushes[5] < 0)
        // A chat that isn't full yet doesn't scroll, and one that scrolls back is left alone.
        #expect(ChatLaunch.push(-80, order: 1, at: 0) == 0)
    }
}
