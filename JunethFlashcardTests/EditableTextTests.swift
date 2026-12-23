import SwiftUI
import Testing
@testable import JunethFlashcard

@MainActor
struct EditableTextTests {
    private nonisolated static let texts = [
        "O(1) constant time",
        "What is the average-case time complexity of searching for a key in a well-distributed hash table?",
        "Computing the hash and indexing into the backing array takes constant time. With low collision chains, probing or bucket traversal stays bounded by a small constant.",
        "When is the implication P → Q false?",
        "bucket = hash(key) % capacity\nreturn table[bucket].find(key)",
        "Client  ── SYN ──▶  Server\nClient  ◀─ SYN-ACK ─ Server"
    ]
    private static let styles: [TextStyle] = [.headline, .answer, .bodyLarge, .body, .bodySmall, .code]

    init() { FontLibrary.registerBundledFonts() }

    /// The card would jump as editing starts if the two differed.
    @Test(arguments: texts, Typeface.allCases)
    func editorTakesTheSameSpaceAsText(text: String, face: Typeface) {
        for style in Self.styles.map({ $0.face(face) }) {
            for width in [504.0, 430, 300] {
                func height(edits: Binding<String>?) -> CGFloat {
                    NSHostingView(rootView: EditableText(
                        label: "", text: text, edits: edits, style: style, color: .ink, prompt: "", finish: {}
                    ).frame(width: width, alignment: .leading).fixedSize()).fittingSize.height
                }
                #expect(height(edits: .constant(text)) == height(edits: nil), "\(style) at \(width)")
            }
        }
    }
}
