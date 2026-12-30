import Foundation

/// A calendar day stored as yyyymmdd, so a time zone change cannot move an entry.
struct Day: Hashable, Comparable {
    let rawValue: Int

    /// Nil unless the number is a real calendar day (20270230 is refused).
    init?(rawValue: Int) {
        let parts = DateComponents(year: rawValue / 10_000, month: rawValue / 100 % 100, day: rawValue % 100)
        guard (1900...9999).contains(rawValue / 10_000),
              parts.isValidDate(in: Self.calendar(.gmt)) else { return nil }
        self.rawValue = rawValue
    }

    /// The day it is at `date` in `timeZone`.
    init(_ date: Date, in timeZone: TimeZone = .current) {
        let parts = Self.calendar(timeZone).dateComponents([.year, .month, .day], from: date)
        rawValue = parts.year! * 10_000 + parts.month! * 100 + parts.day!
    }

    /// Noon of that day on this Mac, for date pickers and formatting. Never stored.
    var date: Date {
        let parts = DateComponents(year: rawValue / 10_000, month: rawValue / 100 % 100, day: rawValue % 100, hour: 12)
        return Self.calendar(.current).date(from: parts)!
    }

    /// "2027-01-15"
    var iso: String { String(format: "%04d-%02d-%02d", rawValue / 10_000, rawValue / 100 % 100, rawValue % 100) }

    /// yyyymm
    var month: Int { rawValue / 100 }

    func startOfMonth(monthsBack: Int = 0) -> Day {
        let months = rawValue / 10_000 * 12 + rawValue / 100 % 100 - 1 - monthsBack
        return Day(rawValue: (months / 12 * 100 + months % 12 + 1) * 100 + 1)!
    }

    static func < (lhs: Day, rhs: Day) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Always Gregorian, whatever calendar the Mac is set to.
    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
