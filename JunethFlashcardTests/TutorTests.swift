import Foundation
import Testing
@testable import JunethFlashcard

/// The learner's API key and instructions for the tutor. The key goes in the real Keychain, under a name of its own.
@MainActor
final class TutorTests {
    private let service = "JunethFlashcardTests.\(UUID().uuidString)"
    private let suite = UUID().uuidString
    private lazy var settings = UserDefaults(suiteName: suite)!

    isolated deinit {
        try? TutorKey(service: service).remove()
        UserDefaults().removePersistentDomain(forName: suite)
    }

    @Test func aKeyIsKeptReplacedAndRemoved() throws {
        let key = TutorKey(service: service)
        #expect(key.ending == nil)
        #expect(try key.read() == nil)

        // Copied with a line break at the end.
        try key.save(" first-test-key-1234\n")
        #expect(key.ending == "1234")
        // As after opening the app again.
        #expect(TutorKey(service: service).ending == "1234")
        #expect(try TutorKey(service: service).read() == "first-test-key-1234")

        try key.save("second-test-key-5678")
        #expect(key.ending == "5678")
        #expect(try key.read() == "second-test-key-5678")
        try key.save("  \n")
        #expect(key.ending == "5678")

        try key.remove()
        #expect(key.ending == nil && TutorKey(service: service).ending == nil)
        #expect(try key.read() == nil)
        try key.remove()
    }

    @Test func aShortKeyIsntShown() throws {
        let key = TutorKey(service: service)
        try key.save("abcd")
        #expect(key.ending == "…")
        #expect(try key.read() == "abcd")
    }

    @Test func instructionsAreTheStandardOnesUntilTheyreChanged() {
        #expect(TutorPrompt.current(in: settings) == TutorPrompt.standard)
        settings.set("Be brief.", forKey: TutorPrompt.storageKey)
        #expect(TutorPrompt.current(in: settings) == "Be brief.")
        settings.set(" \n", forKey: TutorPrompt.storageKey)
        #expect(TutorPrompt.current(in: settings) == TutorPrompt.standard)
    }
}
