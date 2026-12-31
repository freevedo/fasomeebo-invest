import Foundation

/// The figures and chart series of the overview, for one filter.
struct Overview {
    struct Point: Equatable {
        var day: Day
        var addedXOF: Int64
        var totalXOF: Int64
    }

    struct Share<Key: Hashable>: Equatable {
        var key: Key
        var amountXOF: Int64
    }

    struct Month: Equatable {
        /// yyyymm
        var id: Int
        var totalXOF: Int64
        var projects: [Share<UUID?>]
    }

    /// The days covered: up to today, and from the first entry when no period is chosen.
    let days: ClosedRange<Day>
    /// Expenses kept by the filter, oldest first. Family support is never invested.
    let investments: [ExpenseEntry]
    let support: [ExpenseEntry]
    let investedXOF: Int64
    /// In the last month of the period.
    let investedLastMonthXOF: Int64
    /// Fees belong to their sender, and to no project.
    let feesXOF: Int64
    /// On the last day of the period, for all projects. People at zero are left out, largest first.
    let balances: [(personID: UUID, balance: PersonBalance)]
    /// One point per day with an investment.
    let cumulative: [Point]
    /// Every month of the period, empty ones included.
    let months: [Month]
    /// The route of the money, with the smallest people and projects together, then with everyone.
    let flow: Flow
    let fullFlow: Flow

    var lastMonth: Int { days.upperBound.month }
    var heldXOF: Int64 { balances.reduce(0) { $0 + max($1.balance.heldXOF, 0) } }
    var owedXOF: Int64 { balances.reduce(0) { $0 - min($1.balance.heldXOF, 0) } }

    init(transfers: [TransferEntry], expenses: [ExpenseEntry], ownerID: UUID, filter: EntryFilter, today: Day) {
        let first = (transfers.map(\.day) + expenses.map(\.day)).min() ?? today
        // An entry dated after today, as after a clock change, still counts when no period is chosen.
        let last = max(today, (transfers.map(\.day) + expenses.map(\.day)).max() ?? today)
        let days = filter.days(today: today) ?? first...last
        self.days = days

        let kept = expenses
            .filter { filter.includes(day: $0.day.rawValue, projectID: $0.projectID, people: [$0.payerID], today: today) }
            .sorted { ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString) }
        let investments = kept.filter(\.isInvestment)
        self.investments = investments
        support = kept.filter { !$0.isInvestment }
        investedXOF = Balances.invested(kept)
        investedLastMonthXOF = Balances.invested(kept.filter { $0.day.month == days.upperBound.month })

        feesXOF = Balances.fees(transfers.filter {
            days.contains($0.day) && (filter.personID == nil || filter.personID == $0.senderID)
        })
        balances = Balances.byPerson(
            transfers: transfers.filter { $0.day <= days.upperBound },
            expenses: expenses.filter { $0.day <= days.upperBound }, ownerID: ownerID)
            .filter { $1.heldXOF != 0 && (filter.personID == nil || filter.personID == $0) }
            .sorted { ($1.value.heldXOF, $0.key.uuidString) < ($0.value.heldXOF, $1.key.uuidString) }
            .map { (personID: $0.key, balance: $0.value) }

        var total: Int64 = 0
        cumulative = Dictionary(grouping: investments, by: \.day).sorted { $0.key < $1.key }.map { day, entries in
            let added = Balances.spent(entries)
            total += added
            return Point(day: day, addedXOF: added, totalXOF: total)
        }

        months = Self.months(investments, days: days)

        func flow(isGrouped: Bool) -> Flow {
            Flow(
                transfers: transfers, expenses: expenses, spending: kept, ownerID: ownerID, filter: filter, days: days,
                isGrouped: isGrouped)
        }
        self.flow = flow(isGrouped: true)
        fullFlow = flow(isGrouped: false)
    }

    /// Every month of these days, empty ones included.
    static func months(_ expenses: [ExpenseEntry], days: ClosedRange<Day>) -> [Month] {
        let byMonth = Dictionary(grouping: expenses, by: \.day.month)
        return sequence(first: days.lowerBound.month) { $0 % 100 == 12 ? $0 + 89 : $0 + 1 }
            .prefix { $0 <= days.upperBound.month }
            .map { month in
                let entries = byMonth[month] ?? []
                return Month(id: month, totalXOF: Balances.spent(entries), projects: shares(entries, by: \.projectID))
            }
    }

    /// Largest first; equal amounts keep the order in which they appear.
    static func shares<Key: Hashable>(_ expenses: [ExpenseEntry], by key: (ExpenseEntry) -> Key) -> [Share<Key>] {
        var shares: [Share<Key>] = []
        var indexes: [Key: Int] = [:]
        for expense in expenses {
            let key = key(expense)
            if let index = indexes[key] {
                shares[index].amountXOF += expense.amountXOF
            } else {
                indexes[key] = shares.count
                shares.append(Share(key: key, amountXOF: expense.amountXOF))
            }
        }
        return shares.enumerated()
            .sorted { ($1.element.amountXOF, $0.offset) < ($0.element.amountXOF, $1.offset) }
            .map(\.element)
    }
}
