import Foundation

nonisolated extension Calendar {
    /// A new day of study starts at 4 in the morning, as in Anki, so a late night counts as the day it began on.
    static let newDayHour = 4

    /// The day of study a moment belongs to, given as that day's midnight.
    func studyDay(for date: Date) -> Date {
        let day = startOfDay(for: date)
        // Goes by the hour on the clock, as 4 am isn't always 4 hours after midnight.
        guard component(.hour, from: date) < Self.newDayHour else { return day }
        return self.date(byAdding: .day, value: -1, to: day) ?? day
    }
}
