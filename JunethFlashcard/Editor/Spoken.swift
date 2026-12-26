import AppKit
import SwiftMath

// What VoiceOver says about a card's page.

// MARK: - Equations

nonisolated extension Latex {
    /// An equation in words, as it would be read out. The LaTeX itself if it can't be drawn.
    static func spoken(_ latex: String) -> String {
        var error: NSError?
        guard let list = MTMathListBuilder.build(fromString: latex, error: &error), error == nil else { return latex }
        // This also puts digits together into numbers.
        let words = say(list.finalized)
        return words.isEmpty ? latex : words
    }

    private static func say(_ list: MTMathList?) -> String {
        var words: [String] = [], wasText = false
        for atom in list?.atoms ?? [] {
            let isText = isText(atom)
            // The letters of a word come one by one.
            if isText, wasText { words[words.count - 1] += atom.nucleus } else if let word = say(atom) { words.append(word) } else { continue }
            wasText = isText && atom.subScript == nil && atom.superScript == nil
        }
        return words.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Whether it's a letter of plain words, as in `\text{otherwise}`. Only its LaTeX says so.
    private static func isText(_ atom: MTMathAtom) -> Bool {
        guard atom.type == .ordinary || atom.type == .variable, atom.nucleus.count == 1 else { return false }
        let list = MTMathList()
        list.atoms = [atom]
        let latex = MTMathListBuilder.mathListToString(list)
        return latex.hasPrefix("\\text{") || latex.hasPrefix("\\mathrm{")
    }

    private static func say(_ atom: MTMathAtom) -> String? {
        if let sum = atom as? MTLargeOperator { return say(sum) }
        guard let base = base(atom) else { return nil }
        var words = base
        if let sub = atom.subScript { words += " sub \(say(sub))" }
        if let power = atom.superScript.map(say) {
            let named = ["2": "squared", "3": "cubed", "′": "prime", "'": "prime"][power]
            words += " " + (named ?? "to the power \(power)" + (power.contains(" ") ? "," : ""))
        }
        return words
    }

    private static func base(_ atom: MTMathAtom) -> String? {
        switch atom {
        case let fraction as MTFraction:
            let top = say(fraction.numerator), bottom = say(fraction.denominator)
            if !fraction.hasRule { return "\(top) choose \(bottom)" }
            // Says where it ends when there's any doubt.
            return top.contains(" ") || bottom.contains(" ") ? "the fraction \(top), over \(bottom), end fraction" : "\(top) over \(bottom)"
        case let root as MTRadical:
            let inside = say(root.radicand), degree = root.degree.map(say) ?? ""
            let name = switch degree {
            case "", "2": "the square root of"
            case "3": "the cube root of"
            default: "the root of degree \(degree) of"
            }
            return "\(name) \(inside)" + (inside.contains(" ") ? ", end root" : "")
        case let inner as MTInner: return [name(inner.leftBoundary), say(inner.innerList), name(inner.rightBoundary)].compactMap { $0 }.filter { $0 != "." }.joined(separator: " ")
        case let accent as MTAccent: return "\(say(accent.innerList)) \(accents[accent.nucleus] ?? "with an accent")"
        case let line as MTOverLine: return "\(say(line.innerList))" + (line.decoration == .line ? " bar" : "")
        case let line as MTUnderLine: return say(line.innerList)
        case let color as MTMathColor: return say(color.innerList)
        case let color as MTMathTextColor: return say(color.innerList)
        case let color as MTMathColorbox: return say(color.innerList)
        case let box as MTBoxed: return say(box.innerList)
        case let enclosed as MTEnclose: return say(enclosed.innerList)
        case let raised as MTRaiseBox: return say(raised.innerList)
        case let choice as MTMathChoice: return say(choice.text)
        case let table as MTMathTable:
            let rows = table.cells.enumerated().map { "row \($0 + 1): " + $1.map(say).filter { !$0.isEmpty }.joined(separator: ", ") }
            return table.cells.count == 1 ? table.cells[0].map(say).joined(separator: " ") : rows.joined(separator: "; ")
        default: return name(atom)
        }
    }

    private static func say(_ sum: MTLargeOperator) -> String {
        let name = operators[sum.nucleus] ?? sum.nucleus
        guard sum.limits || sum.nucleus == "∫" else {
            // A function, such as the logarithm to base 2.
            return [name, sum.subScript.map { "base \(say($0))" }, sum.superScript.map { say($0) == "2" ? "squared" : "to the power \(say($0))" }].compactMap { $0 }.joined(separator: " ")
        }
        let from = sum.subScript.map { sum.nucleus.hasPrefix("lim") ? "as \(say($0))," : sum.superScript == nil ? "over \(say($0))," : "from \(say($0))" }
        return [name, from, sum.superScript.map { "to \(say($0))," }].compactMap { $0 }.joined(separator: " ")
    }

    private static func name(_ atom: MTMathAtom?) -> String? {
        guard let atom, atom.type != .space, atom.type != .style, atom.type != .size, !atom.nucleus.isEmpty else { return nil }
        return symbols[atom.nucleus] ?? atom.nucleus
    }

    private static let operators = [
        "∑": "the sum", "∏": "the product", "∫": "the integral", "⋃": "the union", "⋂": "the intersection",
        "lim": "the limit", "max": "the maximum", "min": "the minimum", "sin": "sine", "cos": "cosine", "tan": "tangent", "ln": "natural log"
    ]
    private static let accents = [
        "\u{0302}": "hat", "\u{20D7}": "vector", "\u{0304}": "bar", "\u{0305}": "bar", "\u{0303}": "tilde", "\u{0307}": "dot", "\u{0308}": "double dot"
    ]
    /// Those that VoiceOver leaves out, or says in a way that doesn't suit maths.
    private static let symbols = [
        "=": "equals", "+": "plus", "-": "minus", "\u{2212}": "minus", "±": "plus or minus", "×": "times", "·": "times", "⋅": "times", "∗": "times",
        "÷": "divided by", "/": "divided by", "<": "is less than", ">": "is greater than", "≤": "is at most", "≥": "is at least", "≠": "is not equal to",
        "≈": "is about", "≡": "is equivalent to", "∈": "in", "∉": "not in", "⊂": "is a subset of", "⊆": "is a subset of or equal to", "∪": "union", "∩": "intersection",
        "→": "to", "⇒": "implies", "⟹": "implies", "⇔": "if and only if", "⟺": "if and only if", "∧": "and", "∨": "or", "¬": "not", "∀": "for all", "∃": "there exists",
        "∞": "infinity", "∂": "partial", "∇": "nabla", "∣": "given", "|": "bar", "!": "factorial", "'": "prime", "′": "prime", "…": "and so on", "⋯": "and so on"
    ]
}

nonisolated extension RichText {
    /// Its words, with equations read out.
    var spoken: String { runs.map { $0.isEquation ? Latex.spoken($0.text) : $0.text }.joined() }
}

// MARK: - Blocks

nonisolated extension Block {
    /// What it is, for when it's written on: "Bullet, level 2, focus".
    var spokenKind: String {
        let kind = switch kind {
        case .title: "Title"
        case .subtitle: "Subtitle"
        case .heading: "Heading"
        case .strong: "Strong"
        case .body: "Body"
        case .bullet: "Bullet"
        case .code: "Code"
        case .equation: "Equation"
        case .separator: "Separator"
        case .image: "Image"
        case .video: "Video"
        }
        return ([kind] + spokenPlace).joined(separator: ", ")
    }

    private var spokenPlace: [String] {
        let bar: String? = switch decoration {
        case .focus: "focus"
        case .block: "block"
        case nil: nil
        }
        return [level > 0 ? "level \(level + 1)" : nil, bar].compactMap { $0 }
    }

    /// All of it, for when it's read. Headings and plain text need no introduction.
    var spoken: String {
        let kind: String? = switch kind {
        case .bullet: "Bullet"
        case .code: "Code"
        default: nil
        }
        let place = ([kind].compactMap { $0 } + spokenPlace).joined(separator: ", ")
        return place.isEmpty ? text.spoken : "\(place.prefix(1).uppercased() + place.dropFirst()), \(text.spoken)"
    }
}

// MARK: - Announcements

enum Announcement {
    /// Has VoiceOver say something that no element on screen would tell.
    static func post(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled, let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }
}

/// Something that can be done to a block without the pointer.
struct BlockAction: Identifiable {
    let name: String
    let run: () -> Void
    var id: String { name }
}

extension PageEditor {
    /// What the dots, the menus and a click on an equation do, for VoiceOver.
    func actions(for id: Block.ID) -> [BlockAction] {
        guard let index = page.blocks.firstIndex(where: { $0.id == id }) else { return [] }
        let block = page.blocks[index]
        var actions: [BlockAction] = []
        for place in 0..<block.text.length {
            if let latex = block.text.equation(at: place) {
                actions.append(BlockAction(name: "Edit equation \(Latex.spoken(latex))") { self.openEquation(at: place, in: id) })
            }
        }
        if let size = block.picture?.size {
            actions += Picture.Size.allCases.filter { $0 != size }.map { size in BlockAction(name: "Size: \(size.name)") { self.resize(id, to: size) } }
        }
        // The title stays where it is.
        guard index > 0 else { return actions }
        if index > 1 { actions.append(BlockAction(name: "Move up") { self.move(id, by: -1) }) }
        if index + 1 < page.blocks.count { actions.append(BlockAction(name: "Move down") { self.move(id, by: 1) }) }
        actions.append(BlockAction(name: "Delete \(block.spokenKind.lowercased())") { self.delete(id) })
        return actions
    }
}
