import Foundation

/// How much a model thinks before it answers, from least to most. The names are those that Gemini's `thinking_level` and
/// Claude Code's `--effort` take.
nonisolated enum ThinkingLevel: String, Codable, CaseIterable, Comparable, Identifiable, Sendable {
    case minimal, low, medium, high, xhigh, max

    var id: Self { self }

    var name: String {
        switch self {
        case .minimal: "Minimal"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .xhigh: "Extra high"
        case .max: "Max"
        }
    }

    /// How far along it is, for its symbol.
    var share: Double { Double(Self.allCases.firstIndex(of: self)! + 1) / Double(Self.allCases.count) }

    static func < (left: Self, right: Self) -> Bool { left.share < right.share }

    /// This level if it's one of those, or else the nearest below it, as Claude Code does by itself. `nil` if there are none.
    func nearest(in levels: [ThinkingLevel]) -> ThinkingLevel? { levels.filter { $0 <= self }.max() ?? levels.min() }
}
