import Foundation
import Testing
@testable import JunethFlashcard

@MainActor
struct ParsingTests {
    @Test func readsAndWritesHex() {
        #expect(RGB(hex: "#191b23")?.hex == "#191B23")
        #expect(RGB(hex: "fa0")?.hex == "#FFAA00")
        #expect(RGB(hex: "#12345") == nil)
        #expect(RGB(hex: "purple") == nil)
    }
}
