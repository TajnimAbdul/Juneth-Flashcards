import AppKit
import SwiftUI
import Testing
@testable import JunethFlashcard

/// A card that goes on fades out at that end, and only there.
@MainActor
struct CardFadeTests {
    private struct Long: View {
        @State var place: ScrollPosition
        var length: CGFloat = 1000
        var isOn = true

        var body: some View {
            VStack(spacing: 0) {
                // Keeps it out of the title bar, which would push it down.
                Color.white.frame(height: 40)
                ScrollView { Color.black.frame(height: length) }
                    .scrollPosition($place)
                    .scrollIndicators(.never)
                    .fadesWhereItGoesOn(isOn)
                    .frame(height: 300)
            }
            .background(.white)
        }
    }

    /// How dark it is at the top, in the middle and at the bottom, from 0 to 1.
    private func darkness(_ view: Long, _ name: String) async throws -> [Double] {
        let image = try await Snapshot.draw(view, CGSize(width: 100, height: 340), .light, name: "fade-\(name)"), scale = CGFloat(image.pixelsWide) / 100, top = CGFloat(image.pixelsHigh) - 300 * scale
        return try [3, 150, 297].map { 1 - Double(try #require(image.colorAt(x: Int(50 * scale), y: Int(top + $0 * scale))?.usingColorSpace(.sRGB)).redComponent) }
    }

    @Test func itFadesOnlyWhereThereIsMore() async throws {
        let top = try await darkness(Long(place: ScrollPosition(y: 0)), "top")
        #expect(top[0] > 0.95 && top[1] > 0.95 && top[2] < 0.2, "\(top)")
        let middle = try await darkness(Long(place: ScrollPosition(y: 300)), "middle")
        #expect(middle[0] < 0.2 && middle[1] > 0.95 && middle[2] < 0.2, "\(middle)")
        let bottom = try await darkness(Long(place: ScrollPosition(y: 700)), "bottom")
        #expect(bottom[0] < 0.2 && bottom[1] > 0.95 && bottom[2] > 0.95, "\(bottom)")
    }

    @Test func oneThatFitsDoesNotFade() async throws {
        let whole = try await darkness(Long(place: ScrollPosition(y: 0), length: 300), "whole"), off = try await darkness(Long(place: ScrollPosition(y: 300), isOn: false), "off")
        #expect(whole.allSatisfy { $0 > 0.95 } && off.allSatisfy { $0 > 0.95 }, "\(whole) \(off)")
    }

    @Test(arguments: [ColorScheme.light, .dark]) func howItLooks(scheme: ColorScheme) async throws {
        let kit = try TutorKit(FakeGemini()), size = CGSize(width: 730, height: 760)
        let settings = SettingsCard(section: .prompt, deck: SettingsDeck().deck, key: kit.key, isStudying: false, room: 700, start: 190)
            .environment(kit.store).environment(\.tutor, kit.tutor).defaultAppStorage(kit.settings).padding(30)
        #expect(try await Snapshot.draw(settings, size, scheme, name: "fade-settings").colors > 4)
        var card = Card(question: "", answer: "", dueOn: .distantFuture, reviewedOn: .distantPast)
        card[.front] = [Block(.title, "A long card")] + (1...30).map { Block(.body, "Line \($0) of a card that goes on for longer than there's room for.") }
        let long = Flashcard(card: card, deck: Deck(title: "Long", cards: [card]), isFlipped: false, room: 700).frame(maxHeight: 700).padding(30)
        #expect(try await Snapshot.draw(long, size, scheme, name: "fade-card").colors > 4)
    }
}
