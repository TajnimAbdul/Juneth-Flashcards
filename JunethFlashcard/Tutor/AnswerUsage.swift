import SwiftUI

/// What one of the tutor's answers took, with all of its rounds.
nonisolated struct AnswerUsage: Codable, Hashable, Sendable {
    /// A `TutorModel`, as it's saved.
    var model: String
    /// In tokens. Everything the model read: the chat so far, the cards and its instructions, also if it had just read them.
    var input = 0
    /// What it wrote, with what it thought.
    var output = 0
    /// In dollars. For Claude, it's what its API would charge, if that's known.
    var cost: Double?
    /// Whether it went by a plan, so that the cost isn't charged.
    var isOnPlan = false
    /// It was stopped or cut off, so it's only about right.
    var isEstimated = false
    /// What it cost to work out the card's prerequisites or sum up another chat first, in dollars.
    var preparation: Double?

    var total: Int { input + output }

    static func + (one: AnswerUsage, other: AnswerUsage) -> AnswerUsage {
        func add(_ one: Double?, _ other: Double?) -> Double? { one == nil && other == nil ? nil : (one ?? 0) + (other ?? 0) }
        var sum = other
        sum.preparation = add(one.preparation, other.preparation)
        // After another service couldn't answer, only the one that did counts.
        guard one.isOnPlan == other.isOnPlan else { return sum }
        (sum.input, sum.output, sum.cost) = (one.input + other.input, one.output + other.output, add(one.cost, other.cost))
        sum.isEstimated = one.isEstimated || other.isEstimated
        return sum
    }
}

/// What's shown for answers that go by a plan, which cost nothing by themselves.
nonisolated enum PlanUsage: String, CaseIterable, Sendable {
    case tokens, cost

    static let storageKey = "tutorPlanUsage"

    var name: String {
        switch self {
        case .tokens: "Tokens"
        case .cost: "Tokens and cost"
        }
    }
}

nonisolated extension Double {
    /// Dollars for a single answer, which is often less than a cent: `$0.0035`.
    var smallDollarText: String {
        guard self > 0, self < 0.01 else { return dollarText }
        guard self >= 0.0001 else { return "Under $0.0001" }
        return String(format: self < 0.001 ? "$%.4f" : "$%.3f", locale: Locale(identifier: "en_US_POSIX"), self)
    }
}

/// Whose usage is open in the chat.
@Observable
final class OpenUsage {
    var message: TutorChat.Message.ID?
}

/// What an answer took, over the dots that open it.
struct AnswerUsageCard: View {
    /// `nil` if it wasn't kept.
    let usage: AnswerUsage?
    let name: (TutorModel) -> String
    let look: ChatLook
    /// Opens what all chats have taken.
    let showAll: () -> Void

    static let width: CGFloat = 250

    @AppStorage private var plan: PlanUsage

    init(usage: AnswerUsage?, name: @escaping (TutorModel) -> String, look: ChatLook, settings: UserDefaults, showAll: @escaping () -> Void) {
        (self.usage, self.name, self.look, self.showAll) = (usage, name, look, showAll)
        _plan = AppStorage(wrappedValue: .tokens, PlanUsage.storageKey, store: settings)
    }

    /// What the API would charge for an answer that went by a plan, if the learner wants to see it.
    private var planCost: Double? { usage.flatMap { $0.isOnPlan && plan == .cost ? $0.cost : nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: Spacing.sm) {
                Text("AI usage").foregroundStyle(look.text)
                Spacer(minLength: 0)
                if let model = usage.flatMap({ TutorModel.named($0.model) }) { Text(name(model)).foregroundStyle(look.muted).lineLimit(1) }
            }
            .textStyle(.label.face(look.typeface))
            .padding(.horizontal, 8)
            if let usage {
                VStack(spacing: 2) {
                    row("Input", tokens(usage.input))
                    row("Output", tokens(usage.output))
                    row("Total", tokens(usage.total), isStrong: true)
                    if let planCost {
                        row("API price", planCost.smallDollarText)
                    } else if usage.isOnPlan {
                        row("Cost", "Claude plan")
                    } else if let cost = usage.cost {
                        row("Cost", cost.smallDollarText)
                    }
                    if let preparation = usage.preparation, preparation > 0 {
                        row("Preparation", preparation.smallDollarText).help("Working out what to know before the card, or summing up the last chat")
                    }
                }
                if planCost != nil { note("Not charged, as it's on your Claude plan.") }
                if usage.isEstimated { note("The answer was stopped, so this is an estimate.") }
            } else {
                note("It wasn't kept for this answer.")
            }
            Button(action: showAll) {
                Text("View AI usage")
                    .textStyle(.label.face(look.typeface))
                    .foregroundStyle(look.text)
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .lightsUp(in: .rect(cornerRadius: 9), look.hoverLight)
                    .background(look.ink.color(0.08), in: .rect(cornerRadius: 9))
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .frame(width: Self.width)
        .modifier(FloatingGlass(shape: .rect(cornerRadius: 18), look: look))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Usage of this answer")
    }

    private func tokens(_ count: Int) -> String { "\(count.formatted()) \(count == 1 ? "token" : "tokens")" }

    private func row(_ name: String, _ value: String, isStrong: Bool = false) -> some View {
        HStack(spacing: Spacing.sm) {
            Text(name).foregroundStyle(look.muted)
            Spacer(minLength: 0)
            Text(value).monospacedDigit().foregroundStyle(look.text)
        }
        .textStyle(isStrong ? .label.face(look.typeface) : .bodySmall.face(look.typeface))
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(look.field.opacity(isStrong ? 1 : 0), in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text).textStyle(.bodySmall.face(look.typeface)).foregroundStyle(look.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8)
    }
}

/// Where the dots are that the usage is open over.
struct DotsPlace: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}
