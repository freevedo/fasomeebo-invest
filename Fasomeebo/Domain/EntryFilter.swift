import Foundation

/// The global filter of the overview and the journal.
struct EntryFilter: Equatable {
    enum Period: Equatable {
        case all, thisMonth, thisYear, last12Months
        case custom(ClosedRange<Day>)
    }

    var period = Period.all
    var projectID: UUID?
    var personID: UUID?

    var isActive: Bool { self != EntryFilter() }

    /// Nil for all periods. Never ends after today, unless it starts after it.
    func days(today: Day) -> ClosedRange<Day>? {
        switch period {
        case .all: nil
        case .thisMonth: today.startOfMonth()...today
        case .thisYear: Day(rawValue: today.rawValue / 10_000 * 10_000 + 101)!...today
        // This month and the eleven before it.
        case .last12Months: today.startOfMonth(monthsBack: 11)...today
        case .custom(let days): days.lowerBound...max(days.lowerBound, min(days.upperBound, today))
        }
    }

    /// `projectID` is the project money was spent on: a transfer has none, so a project filter hides it.
    /// `people` are those who took part.
    func includes(day: Int, projectID: UUID?, people: [UUID?], today: Day = Day(.now)) -> Bool {
        if let days = days(today: today), !(days.lowerBound.rawValue...days.upperBound.rawValue).contains(day) {
            return false
        }
        if let wanted = self.projectID, wanted != projectID { return false }
        if let wanted = personID, !people.contains(wanted) { return false }
        return true
    }
}
