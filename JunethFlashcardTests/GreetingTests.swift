import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

@MainActor
struct GreetingTests {
    private static let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private func greetings(from hour: Int, count: Int) -> [String] {
        let start = DateComponents(calendar: Self.calendar, year: 2027, month: 1, day: 1, hour: hour).date!
        return (0..<count).map { Greeting.at(start + Double($0) * 60, calendar: Self.calendar) }
    }

    /// Every minute has another one than the minute before, and all of them come round.
    @Test func allComeRoundInTurn() {
        #expect(Set(Greeting.anytime).count == 30 && !Greeting.anytime.contains { $0.contains(",") })
        let hour = greetings(from: 9, count: 60)
        #expect(zip(hour, hour.dropFirst()).allSatisfy { $0 != $1 })
        #expect(Set(hour.prefix(31)) == Set(Greeting.anytime + ["Good morning"]))
    }

    @Test func staysForTheWholeMinute() {
        let start = DateComponents(calendar: Self.calendar, year: 2027, month: 1, day: 1, hour: 9).date!
        #expect(Greeting.at(start) == Greeting.at(start + 59.9) && Greeting.at(start) != Greeting.at(start + 60))
    }

    @Test(arguments: [(3, "Good evening"), (4, "Good morning"), (12, "Good afternoon"), (18, "Good evening")])
    func oneGoesByTheTimeOfDay(hour: Int, text: String) {
        #expect(greetings(from: hour, count: 31).filter { !Greeting.anytime.contains($0) } == [text])
    }

    /// On one line, also in the narrowest window.
    @Test(arguments: Greeting.anytime + ["Good afternoon"]) func fitsTheLine(greeting: String) {
        #expect(NSHostingView(rootView: GreetingLine(greeting: greeting, headline: "1,000 cards to review today")).fittingSize.width <= 896)
    }

    /// Once it has rolled into place, it looks just as if it had been there from the start, and nothing is left of the old one.
    @Test(arguments: [1, 9]) func theNewOneSettlesInItsPlace(index: Int) async throws {
        let shown = Shown(Greeting.anytime[index - 1]), window = window(shown), other = self.window(Shown(Greeting.anytime[index]))
        defer { [window, other].forEach { $0.close() } }
        /// How much of the picture isn't as if the new one had been there from the start.
        func difference() throws -> Double { try self.difference(Snapshot.draw(window, name: "greeting"), Snapshot.draw(other, name: "greeting-fresh")) }
        try await Task.sleep(for: .milliseconds(300))
        // Both are there, and not the same.
        var last = try difference()
        #expect(last > 0.01)
        shown.greeting = Greeting.anytime[index]
        // It takes longer while other tests run. Twice in a row, as it goes a little too far before it settles.
        var matches = 0
        for _ in 0..<100 where matches < 2 {
            try await Task.sleep(for: .milliseconds(200))
            last = try difference()
            matches = last < 0.002 ? matches + 1 : 0
        }
        #expect(matches == 2, "\(last) of it is different")
    }

    private func window(_ shown: Shown) -> NSWindow {
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 900, height: 140), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Stage(shown: shown))
        window.orderBack(nil)
        return window
    }

    /// The share of the picture that isn't the same in both.
    private func difference(_ one: NSBitmapImageRep, _ other: NSBitmapImageRep) -> Double {
        var different = 0, all = 0
        for x in stride(from: 0, to: min(one.pixelsWide, other.pixelsWide), by: 3) {
            for y in stride(from: 0, to: min(one.pixelsHigh, other.pixelsHigh), by: 3) {
                all += 1
                if abs((one.colorAt(x: x, y: y)?.redComponent ?? 0) - (other.colorAt(x: x, y: y)?.redComponent ?? 0)) > 0.2 { different += 1 }
            }
        }
        return Double(different) / Double(max(1, all))
    }

    @Observable final class Shown {
        var greeting: String
        init(_ greeting: String) { self.greeting = greeting }
    }

    private struct Stage: View {
        let shown: Shown

        var body: some View {
            GreetingLine(greeting: shown.greeting, headline: "12 cards to review today").frame(width: 900, height: 140).background(Color.surfaceCard)
        }
    }
}
