import SwiftUI

/// What the tutor has cost this month in all chats, on the same glass as the box to write in.
struct UsagePanel: View {
    let spending: TutorSpending
    let date: Date
    let look: ChatLook
    let close: () -> Void

    /// Zero for none.
    @AppStorage private var limit: Double

    init(tutor: Tutor, look: ChatLook, close: @escaping () -> Void) {
        (spending, date, self.look, self.close) = (tutor.spending, tutor.now(), look, close)
        _limit = AppStorage(wrappedValue: 0, TutorSpending.limitKey, store: tutor.settings)
    }

    private var spent: Double { spending.spent(in: date) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack {
                Text("AI usage").textStyle(.labelLarge.face(look.typeface))
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).frame(width: 26, height: 26).lightsUp(in: .circle, look.hoverLight)
                }
                .buttonStyle(.plain)
                // In line with what's under it, as only the cross can be seen.
                .padding(.trailing, -7)
                .help("Close")
                .accessibilityLabel("Close usage")
            }
            .frame(height: 20)
            VStack(alignment: .leading, spacing: Spacing.sm) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                    Text(date, format: .dateTime.month(.wide)).textStyle(.labelLarge.face(look.typeface))
                    if let end = Calendar.current.dateInterval(of: .month, for: date)?.end {
                        Text("Resets \(end.formatted(.dateTime.day().month(.wide)))").textStyle(.bodySmall.face(look.typeface)).foregroundStyle(look.muted)
                    }
                    Spacer(minLength: 0)
                    Text(limit > 0 ? "\(spent.dollarText) / \(limit.dollarText) used" : "\(spent.dollarText) used").textStyle(.labelLarge.face(look.typeface))
                }
                .lineLimit(1)
                if limit > 0 { bar }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: Spacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Monthly limit").textStyle(.labelLarge.face(look.typeface))
                    Text("Goes by the paid tier's prices, without Google searches. Answers you stop are estimated. The free tier is free.")
                        .textStyle(.bodySmall.face(look.typeface))
                        .foregroundStyle(look.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                limitMenu
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .modifier(FloatingGlass(shape: .rect(cornerRadius: 20), look: look))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("AI usage")
    }

    private var bar: some View {
        let color = spent >= limit ? Color.again : Color.good
        return Capsule()
            .fill(color.opacity(0.18))
            .overlay(alignment: .leading) {
                GeometryReader { space in
                    // At least a dot, once anything has been used.
                    if spent > 0 { Capsule().fill(color).frame(width: max(space.size.height, space.size.width * min(1, spent / limit))) }
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
    }

    private var limitMenu: some View {
        Menu {
            Picker("Monthly limit", selection: $limit) {
                ForEach(TutorSpending.limits, id: \.self) { Text(TutorSpending.text(limit: $0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            ChatCapsule(text: limit > 0 ? "Change" : "Set a limit", look: look)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Monthly limit")
        .accessibilityValue(TutorSpending.text(limit: limit))
    }
}
