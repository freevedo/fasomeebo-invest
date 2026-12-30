import Foundation

/// A transfer or an expense, as listed in the journal.
enum JournalEntry: Hashable {
    case transfer(Transfer)
    case expense(Expense)

    var day: Int {
        switch self {
        case .transfer(let transfer): transfer.day
        case .expense(let expense): expense.day
        }
    }

    var id: UUID {
        switch self {
        case .transfer(let transfer): transfer.id
        case .expense(let expense): expense.id
        }
    }

    var createdAt: Date {
        switch self {
        case .transfer(let transfer): transfer.createdAt
        case .expense(let expense): expense.createdAt
        }
    }

    var title: String {
        let unknown = String(localized: "Non renseigné")
        return switch self {
        case .transfer(let transfer): "\(transfer.sender?.name ?? unknown) → \(transfer.recipient?.name ?? unknown)"
        case .expense(let expense): expense.project?.name ?? unknown
        }
    }

    var kindLabel: String {
        switch self {
        case .transfer: String(localized: "Transfert")
        case .expense: String(localized: "Dépense")
        }
    }

    var symbol: String {
        switch self {
        case .transfer: "arrow.left.arrow.right"
        case .expense: "cart"
        }
    }

    /// What arrived, or what was spent.
    var amountXOF: Int64 {
        switch self {
        case .transfer(let transfer): transfer.receivedXOF
        case .expense(let expense): expense.amountXOF
        }
    }

    /// The amount sent, when it was in euros.
    var euros: Money? {
        guard case .transfer(let transfer) = self, transfer.currencyRaw == Currency.eur.rawValue else { return nil }
        return Money(minor: transfer.amountMinor, currency: .eur)
    }

    /// In the order in which they were added.
    var receipts: [Attachment] {
        let receipts = switch self {
        case .transfer(let transfer): transfer.attachments
        case .expense(let expense): expense.attachments
        }
        return (receipts ?? []).sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
    }

    var receiptCount: Int {
        switch self {
        case .transfer(let transfer): transfer.attachments?.count ?? 0
        case .expense(let expense): expense.attachments?.count ?? 0
        }
    }

    func passes(_ filter: EntryFilter) -> Bool {
        switch self {
        case .transfer(let transfer):
            filter.includes(day: transfer.day, projectID: nil, people: [transfer.sender?.id, transfer.recipient?.id])
        case .expense(let expense):
            filter.includes(day: expense.day, projectID: expense.project?.id, people: [expense.payer?.id])
        }
    }

    /// Every word must be found, whatever its accents and capitals; or the whole search is part of an amount.
    func matches(_ search: String) -> Bool {
        let words = Self.folded(search).split(whereSeparator: \.isWhitespace)
        if words.isEmpty { return true }
        let text = Self.folded(searchedTexts.compactMap { $0 }.joined(separator: "\n"))
        if words.allSatisfy({ text.contains($0) }) { return true }
        let compact = words.joined()
        return [AmountText.number(amountXOF, .xof), euros.map { AmountText.number($0.minor, .eur) }]
            .compactMap { $0?.filter { !$0.isWhitespace } }
            .contains { $0.contains(compact) }
    }

    private var searchedTexts: [String?] {
        switch self {
        case .transfer(let transfer):
            [kindLabel, transfer.sender?.name, transfer.recipient?.name, transfer.intendedProject?.name,
             transfer.method?.label, transfer.note]
        case .expense(let expense):
            [kindLabel, expense.project?.name, expense.payer?.name, expense.category.label, expense.supplier,
             expense.note]
        }
    }

    private static func folded(_ text: String) -> String {
        text.replacingOccurrences(of: "’", with: "'")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
    }
}

/// The journal as listed: newest first, by month.
struct JournalMonth: Identifiable {
    /// yyyymm
    let id: Int
    let entries: [JournalEntry]

    var title: String {
        guard let first = Day(rawValue: id * 100 + 1) else { return String(localized: "Date inconnue") }
        let title = first.date.formatted(.dateTime.month(.wide).year())
        return title.prefix(1).uppercased() + title.dropFirst()
    }

    /// Nil when an expense cannot be read.
    var spentXOF: Int64? {
        let expenses = entries.compactMap { if case .expense(let expense) = $0 { expense } else { nil } }
        return (try? expenses.map(ExpenseEntry.init)).map(Balances.spent)
    }

    static func count(_ months: [JournalMonth]) -> Int { months.reduce(0) { $0 + $1.entries.count } }

    /// The first months that hold at least `count` entries. Never part of a month, whose total would look wrong.
    static func newest(_ count: Int, of months: [JournalMonth]) -> [JournalMonth] {
        var shown = 0
        return Array(months.prefix { month in
            defer { shown += month.entries.count }
            return shown < count
        })
    }

    static func months(
        _ transfers: [Transfer], _ expenses: [Expense], matching search: String, filter: EntryFilter = EntryFilter()
    ) -> [JournalMonth] {
        let entries = (transfers.map(JournalEntry.transfer) + expenses.map(JournalEntry.expense))
            .filter { $0.passes(filter) && $0.matches(search) }
            .sorted { ($0.day, $0.createdAt) > ($1.day, $1.createdAt) }
        return Dictionary(grouping: entries) { $0.day / 100 }
            .map { JournalMonth(id: $0.key, entries: $0.value) }
            .sorted { $0.id > $1.id }
    }
}
