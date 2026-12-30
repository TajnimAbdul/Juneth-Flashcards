import SwiftUI

/// A card's versions, newest first, in place of the style controls. A click on one shows it on the card.
struct HistoryList: View {
    let card: Card
    let palette: StudyPalette
    /// The version that's on the card.
    let selected: UUID?
    let select: (CardHistory.Entry) -> Void
    let back: () -> Void

    @Environment(LibraryStore.self) private var store

    var body: some View {
        let versions = store.versions(of: card.id)
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: Spacing.xs) {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.text)
                }
                .buttonStyle(QuietCircleButtonStyle(diameter: 28))
                .help("Back to Style")
                .accessibilityLabel("Back to Style")
                Text("History").textStyle(.title).foregroundStyle(palette.text).accessibilityAddTraits(.isHeader)
            }
            // The arrow's light reaches past it.
            .padding(.leading, -Spacing.sm)
            .padding([.top, .horizontal], Spacing.md)

            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    ForEach(HistoryDay.days(of: versions, today: store.today)) { day in
                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            Text(day.name)
                                .textStyle(.section)
                                .textCase(.uppercase)
                                .foregroundStyle(palette.text.opacity(0.8))
                                .accessibilityAddTraits(.isHeader)
                                .padding(.bottom, Spacing.xs)
                            ForEach(day.versions) { row($0) }
                        }
                    }
                    if versions.count < 2 {
                        Text("Changes to this card will show up here.").textStyle(.bodySmall).foregroundStyle(palette.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .bottom], Spacing.md)
                .animation(Motion.queue, value: versions.map(\.id))
            }
            .scrollIndicators(.never)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func row(_ version: CardHistory.Entry) -> some View {
        let isSelected = version.id == selected, shape = RoundedRectangle(cornerRadius: Radius.field)
        return Button { select(version) } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(HistoryDay.time(version.date)).textStyle(.label).foregroundStyle(palette.text).monospacedDigit()
                    Spacer()
                    if version.isCurrent { Text("Current").textStyle(.labelSmall).foregroundStyle(palette.muted) }
                }
                Text(version.summary).textStyle(.bodySmall).foregroundStyle(palette.muted)
                if let origin = version.restoredFrom {
                    Text("Restored from \(HistoryDay.moment(origin.date, today: store.today))").textStyle(.bodySmall).foregroundStyle(palette.muted)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, Spacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lightsUp(in: shape, palette.hoverLight)
            .background(palette.fontButton(isActive: isSelected), in: shape)
            .overlay(shape.strokeBorder(palette.fontButtonBorder(isActive: isSelected)))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

nonisolated extension CardHistory.Entry {
    /// Who wrote it, and where.
    var summary: String {
        let author = switch author {
        case .you: "You"
        case .claude: "Claude"
        case .tutor: "Tutor"
        }
        let place: String? = switch sides {
        case [.front]: "Question"
        case [.back]: "Answer"
        case [.front, .back]: "Both sides"
        default: nil
        }
        return [author, place].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The versions from one day of study.
nonisolated struct HistoryDay: Identifiable, Hashable {
    /// That day's midnight.
    let id: Date
    let name: String
    let versions: [CardHistory.Entry]

    static func days(of versions: [CardHistory.Entry], today: Date, calendar: Calendar = .current) -> [HistoryDay] {
        var days: [(day: Date, versions: [CardHistory.Entry])] = []
        for version in versions {
            let day = calendar.studyDay(for: version.date)
            if days.last?.day == day { days[days.count - 1].versions.append(version) } else { days.append((day, [version])) }
        }
        return days.map { HistoryDay(id: $0.day, name: name(of: $0.day, today: today, calendar: calendar), versions: $0.versions) }
    }

    private static func name(of day: Date, today: Date, calendar: Calendar) -> String {
        switch calendar.dateComponents([.day], from: day, to: today).day {
        case 0: "Today"
        case 1: "Yesterday"
        default: day.formatted(calendar.component(.year, from: day) == calendar.component(.year, from: today)
            ? .dateTime.day().month(.wide) : .dateTime.day().month(.wide).year())
        }
    }

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// The time, with the day if it wasn't today.
    static func moment(_ date: Date, today: Date, calendar: Calendar = .current) -> String {
        let day = calendar.studyDay(for: date)
        return day == today ? time(date) : "\(name(of: day, today: today, calendar: calendar)), \(time(date))"
    }
}
