import Foundation

/// The models the learner can choose from, with what Gemini's cost on the paid tier. The prices are from
/// ai.google.dev/gemini-api/docs/pricing, in December 2026. Claude's go by the learner's own Claude plan.
nonisolated enum TutorModel: String, CaseIterable, Identifiable, Sendable {
    case helium = "gemini-helium"
    case hydrogen = "gemini-4-hydrogen"
    case neon = "gemini-4-neon"
    case carbon = "gemini-4-carbon"
    case sonnet = "claude-sonnet"
    case opus = "claude-opus"

    static let storageKey = "tutorModel"
    static let standard = TutorModel.helium
    static let gemini: [TutorModel] = [.helium, .hydrogen, .neon, .carbon]
    static let claude: [TutorModel] = [.sonnet, .opus]

    /// The one with a name that was saved. One of Claude's that's no longer here, as Haiku was, is Sonnet: with Gemini in its
    /// place, a chat would start to cost something.
    static func named(_ name: String) -> TutorModel? { TutorModel(rawValue: name) ?? (name.hasPrefix("claude-") ? .sonnet : nil) }

    var isClaude: Bool { Self.claude.contains(self) }

    var id: Self { self }

    /// What Claude Code calls it.
    var claudeName: String { String(rawValue.dropFirst("claude-".count)) }

    /// Without its version, which `Tutor.name(of:)` has.
    var name: String {
        switch self {
        case .helium: "Gemini Helium"
        case .hydrogen: "Gemini Hydrogen"
        case .neon: "Gemini Neon"
        case .carbon: "Gemini Carbon"
        case .sonnet: "Claude Sonnet"
        case .opus: "Claude Opus"
        }
    }

    /// With the version that's in what the service calls it, such as `claude-opus-5-6` for "Claude Opus 5.6". Google puts it
    /// before the model's own name. Without a number there, it's only the name.
    func name(as id: String?) -> String {
        guard let version = Self.version(in: id ?? rawValue) else { return name }
        let words = name.split(separator: " ", maxSplits: 1)
        return isClaude ? "\(name) \(version)" : "\(words[0]) \(version) \(words[1])"
    }

    /// The numbers in it, but not a date, which has eight digits.
    static func version(in id: String) -> String? {
        let parts = id.split(separator: "-").drop { $0.wholeMatch(of: /\d{1,2}(\.\d{1,2})?/) == nil }
        let numbers = parts.prefix { $0.wholeMatch(of: /\d{1,2}(\.\d{1,2})?/) != nil }.prefix(2)
        return numbers.isEmpty ? nil : numbers.joined(separator: ".")
    }

    /// What Gemini's take as their thinking level, from aistudio.google.com/docs/thinking, in December 2026. Claude's are
    /// `nil`, as Claude Code says which they take.
    var levels: [ThinkingLevel]? {
        switch self {
        case .helium: [.minimal, .low, .medium, .high, .xhigh]
        case .hydrogen, .neon: [.low, .medium, .high, .xhigh]
        case .carbon: [.low, .medium, .high]
        case .sonnet, .opus: nil
        }
    }

    /// What it has until the learner chooses, which is the service's own standard.
    var standardLevel: ThinkingLevel {
        switch self {
        case .helium, .hydrogen, .neon: .high
        case .carbon, .sonnet, .opus: .medium
        }
    }

    /// The symbol of the element it's named after. `nil` for Claude's, which are named after music.
    var element: String? {
        switch self {
        case .helium: "He"
        case .hydrogen: "H"
        case .neon: "Ne"
        case .carbon: "C"
        case .sonnet, .opus: nil
        }
    }

    var detail: String {
        switch self {
        case .helium: "Fast, and works on the free tier."
        case .hydrogen: "Google's everyday model. Works on the free tier."
        case .neon: "Better at hard problems. Costs twice as much as Gemini Helium, on the paid tier only."
        case .carbon: "Google's strongest at reasoning. The dearest, on the paid tier only."
        case .sonnet: "Anthropic's everyday model, and fast. Uses your Claude plan. What you ask goes to Anthropic."
        case .opus: "The strongest Claude. Uses the most of your Claude plan. What you ask goes to Anthropic."
        }
    }

    /// In dollars for a million tokens.
    private var prices: (input: Double, cached: Double, output: Double) {
        switch self {
        case .helium, .hydrogen: (1.5, 0.075, 7.5)
        case .neon: (3, 0.15, 15)
        case .carbon: (4, 0.2, 20)
        case .sonnet, .opus: (0, 0, 0)
        }
    }

    /// About how many tokens it thinks and writes in this time, going by a few answers in December 2026. For one that was stopped, which
    /// never says.
    func written(in time: TimeInterval) -> Int {
        let pace: Double = switch self {
        case .helium, .hydrogen: 230
        case .neon: 90
        case .carbon: 150
        case .sonnet, .opus: 0
        }
        return Int(max(0, time) * pace)
    }

    /// From this day, what Gemini keeps to read again costs a quarter more the first time.
    private static let dearerSince = Date(timeIntervalSince1970: 1_799_712_000)
    /// It keeps nothing shorter than this.
    private static let leastKept = 4096

    /// In dollars, on the paid tier. Google searches aren't in it.
    func cost(of usage: Gemini.Usage, on date: Date) -> Double {
        let cached = min(usage.cached, usage.input)
        let fresh = Double(usage.input - cached) * (date >= Self.dearerSince && usage.input >= Self.leastKept ? 1.25 : 1)
        return (fresh * prices.input + Double(usage.toolUse) * prices.input + Double(cached) * prices.cached
            + Double(usage.output + usage.thought) * prices.output) / 1_000_000
    }

    /// The one the learner chose, unless it's Claude and that's off or isn't set up on this Mac.
    static func current(in defaults: UserDefaults, from offered: [TutorModel] = gemini) -> TutorModel {
        chosen(defaults.string(forKey: storageKey).flatMap(named), from: offered)
    }

    /// Until they choose, it's Claude Sonnet if it's there, which goes by a plan that's paid for already.
    static func chosen(_ model: TutorModel?, from offered: [TutorModel]) -> TutorModel {
        if let model, offered.contains(model) { return model }
        return offered.contains(.sonnet) ? .sonnet : standard
    }
}

/// What the tutor has cost each month on this Mac, and the most it may.
@Observable
final class TutorSpending {
    /// In dollars. Missing or zero for no limit.
    nonisolated static let limitKey = "tutorMonthlyLimit"
    nonisolated static let limits: [Double] = [0, 1, 2, 5, 10, 20, 50]
    private static let key = "tutorSpending"

    @ObservationIgnored private let settings: UserDefaults
    private var months: [String: Double]

    init(settings: UserDefaults) {
        self.settings = settings
        months = settings.dictionary(forKey: Self.key) as? [String: Double] ?? [:]
    }

    private static func month(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    func spent(in date: Date) -> Double { months[Self.month(date)] ?? 0 }

    func add(_ cost: Double, on date: Date) {
        months[Self.month(date), default: 0] += cost
        settings.set(months, forKey: Self.key)
    }

    /// The limit, if this month has reached it.
    func reachedLimit(on date: Date) -> Double? {
        let limit = settings.double(forKey: Self.limitKey)
        return limit > 0 && spent(in: date) >= limit ? limit : nil
    }

    static func text(limit: Double) -> String { limit > 0 ? "$\(Int(limit))" : "No limit" }
}

nonisolated extension Double {
    /// Dollars, as `$0.03`. Anything less than a cent says so.
    var dollarText: String {
        if self <= 0 { return "$0" }
        return self < 0.01 ? "Under $0.01" : String(format: "$%.2f", locale: Locale(identifier: "en_US_POSIX"), self)
    }
}
