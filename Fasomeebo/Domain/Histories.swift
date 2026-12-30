import Foundation

/// The figures of a project's page. The overview's filter does not apply.
struct ProjectHistory {
    let totalXOF: Int64
    /// From the first expense to the last.
    let days: ClosedRange<Day>?
    /// Every month of these days, empty ones included.
    let months: [Overview.Month]

    /// `expenses` are those of the project.
    init(_ expenses: [ExpenseEntry]) {
        totalXOF = Balances.spent(expenses)
        let sorted = expenses.map(\.day).sorted()
        days = sorted.first.map { $0...sorted[sorted.count - 1] }
        months = days.map { Overview.months(expenses, days: $0) } ?? []
    }
}

/// The figures of a person's page. The overview's filter does not apply.
struct PersonHistory {
    let totals: PersonBalance
    /// What each entry adds to the balance: negative when passed on, fee included, or spent.
    let changes: [UUID: Int64]
    /// The balance after the last entry of each month (yyyymm) that has one.
    let monthEnds: [Int: Int64]

    init(transfers: [TransferEntry], expenses: [ExpenseEntry], personID: UUID) {
        func balance(_ transfers: [TransferEntry], _ expenses: [ExpenseEntry]) -> PersonBalance {
            Balances.totals(transfers: transfers, expenses: expenses)[personID] ?? PersonBalance()
        }
        totals = balance(transfers, expenses)
        let signed = transfers.map { (id: $0.id, day: $0.day, change: balance([$0], []).heldXOF) }
            + expenses.map { (id: $0.id, day: $0.day, change: balance([], [$0]).heldXOF) }
        changes = Dictionary(uniqueKeysWithValues: signed.map { ($0.id, $0.change) })
        var held: Int64 = 0, monthEnds: [Int: Int64] = [:]
        for entry in signed.sorted(by: { $0.day < $1.day }) {
            held += entry.change
            monthEnds[entry.day.month] = held
        }
        self.monthEnds = monthEnds
    }
}
