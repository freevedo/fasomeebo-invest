import AppKit
import SwiftData
import Testing
@testable import Fasomeebo

@MainActor
struct EntryTests {
    private let state: AppState
    private let owner: Person
    private let manager: Person
    private let project: Project
    private let day = Day(rawValue: 20270110)!
    private let today = Day(rawValue: 20270115)!

    init() throws {
        state = try AppState(Store.inMemory())
        owner = try state.repository.seedOwner()
        manager = try state.repository.addPerson(name: "Issa", role: .manager)
        project = try state.repository.addProject(name: "Vérger de Koudougou", kind: .plantation, startDay: day)
    }

    private func transferForm(_ amount: String, _ currency: Currency = .xof) -> TransferForm {
        var form = TransferForm(last: nil, owner: owner)
        form.setCurrency(currency)
        form.amountText = amount
        form.recipient = manager
        form.date = day.date
        return form
    }

    private func expenseForm(_ amount: String) -> ExpenseForm {
        var form = ExpenseForm(last: nil, owner: owner)
        form.amountText = amount
        form.project = project
        form.payer = manager
        form.date = day.date
        return form
    }

    private func held() throws -> Int64? {
        try Balances.byPerson(
            transfers: state.repository.transferEntries(), expenses: state.repository.expenseEntries(),
            ownerID: owner.id)[manager.id]?.heldXOF
    }

    // MARK: Amounts

    @Test(arguments: [
        ("350000", .xof, 350_000), ("350 000", .xof, 350_000), ("350\u{202F}000", .xof, 350_000),
        ("350.000", .xof, 350_000), ("350,5", .xof, nil), ("350.00", .xof, nil),
        ("500", .eur, 50_000), ("500,5", .eur, 50_050), ("1 500.05", .eur, 150_005),
        ("1.500", .eur, nil), ("1,234,5", .eur, nil), ("-4,90", .eur, -490),
        ("", .eur, nil), ("abc", .xof, nil), ("٣", .xof, nil), ("99999999999999999999", .xof, .max),
    ] as [(String, Currency, Int64?)])
    func amountsAreReadExactlyOrRefused(text: String, currency: Currency, minor: Int64?) {
        #expect(AmountText.minor(text, currency) == minor)
    }

    @Test(arguments: [0, 1, 99, 100, 50_000, 123_456_789, 1_000_000_000_000] as [Int64])
    func shownAmountsReadBackTheSame(minor: Int64) {
        for currency in Currency.allCases {
            #expect(AmountText.minor(AmountText.number(minor, currency), currency) == minor)
        }
    }

    // MARK: Transfer form

    @Test func receivedFollowsTheAmountUntilOverwritten() {
        var form = transferForm("500", .eur)
        #expect(form.fields.receivedXOF == 327_979)
        form.received = form.received
        #expect(!form.isReceivedOverwritten)

        form.received = "325 000"
        form.amountText = "600"
        #expect(form.isReceivedOverwritten)
        #expect(form.fields.receivedXOF == 325_000)

        form.resetReceived()
        #expect(form.fields.receivedXOF == 393_574)
    }

    @Test func changingCurrencyKeepsTheFigure() {
        var form = transferForm("500,00", .eur)
        form.setCurrency(.xof)
        #expect(form.fields.amount == Money(minor: 500, currency: .xof))
        #expect(form.fields.receivedXOF == 500)
        form.setCurrency(.eur)
        #expect(form.fields.amount == Money(minor: 50_000, currency: .eur))
    }

    @Test func eachTransferErrorIsUnderItsField() {
        var form = TransferForm(last: nil, owner: owner)
        form.date = day.date
        #expect(Set(form.errors(today: today).keys) == [.amount, .recipient])

        form = transferForm("12", .xof)
        form.recipient = owner
        form.feeText = "-1"
        form.received = "x"
        form.date = Day(rawValue: 20270116)!.date
        #expect(Set(form.errors(today: today).keys) == [.recipient, .fee, .received, .day])
    }

    @Test func whateverTheRepositoryRefusesIsExplained() {
        // The euro amount is allowed, but its value in francs is not.
        #expect(Set(transferForm("9999999999", .eur).errors(today: today).keys) == [.amount])
        #expect(Set(transferForm("99999999999999999999").errors(today: today).keys) == [.amount])
        #expect(Set(expenseForm("99999999999999999999").errors(today: today).keys) == [.amount])
        var form = transferForm("1")
        form.feeText = "99999999999999999999"
        #expect(Set(form.errors(today: today).keys) == [.fee])
        #expect(Set(ExpenseForm(last: nil, owner: nil).errors().keys) == [.amount, .project, .payer])
    }

    @Test func editingShowsWhatWasStored() throws {
        var form = transferForm("500", .eur)
        form.received = "325000"
        form.feeText = "4,90"
        form.method = .mobileMoney
        form.project = project
        form.note = " Clôture "
        let stored = try state.repository.save(form.fields, today: today)

        let edited = TransferForm(editing: stored)
        #expect(edited.isReceivedOverwritten)
        #expect(edited.fields.amount == Money(minor: 50_000, currency: .eur))
        #expect(edited.fields.receivedXOF == 325_000)
        #expect(edited.fields.feeMinor == 490)
        #expect(edited.fields.day == day)
        #expect(edited.method == .mobileMoney && edited.project == project && edited.note == "Clôture")
        #expect(edited.errors(today: today).isEmpty)
    }

    // MARK: Defaults

    @Test func newEntriesRepeatTheLastOneButNotTheIntendedProject() throws {
        var form = transferForm("10")
        form.project = project
        try state.repository.save(form.fields, today: today)
        let next = TransferForm(last: try state.repository.lastTransfer(), owner: owner)
        #expect(next.sender == owner && next.recipient == manager && next.currency == .xof)
        #expect(next.project == nil && next.amountText.isEmpty)

        try state.repository.save(expenseForm("10").fields, today: today)
        #expect(ExpenseForm(last: try state.repository.lastExpense(), owner: owner).payer == manager)

        try state.repository.setArchived(true, manager)
        try state.repository.setArchived(true, project)
        let afterArchiving = ExpenseForm(last: try state.repository.lastExpense(), owner: owner)
        #expect(afterArchiving.payer == nil && afterArchiving.project == nil)
        #expect(TransferForm(last: try state.repository.lastTransfer(), owner: owner).recipient == nil)
    }

    // MARK: The worked case

    @Test func workedCaseCanBeEnteredEditedAndDeleted() throws {
        let transfer = try state.repository.save(transferForm("500 000").fields, today: today)
        let expense = try state.repository.save(expenseForm("350 000").fields, today: today)
        #expect(try held() == 150_000)

        var edited = ExpenseForm(editing: expense)
        edited.amountText = "400000"
        try state.repository.save(edited.fields, to: expense, today: today)
        #expect(try held() == 100_000)

        state.select(.expense(expense))
        state.delete(.expense(expense))
        #expect(state.entry == nil && state.failure == nil)
        #expect(try held() == 500_000)
        state.delete(.transfer(transfer))
        #expect(try held() == nil)
    }

    @Test func duplicatesAreQuestionedUnlessTheEditChangesNothingThatCounts() throws {
        let repository = state.repository
        let transfer = try repository.save(transferForm("500").fields, today: today)
        #expect(try repository.isLikelyDuplicate(transferForm("500").fields))
        #expect(try !repository.isLikelyDuplicate(transferForm("501").fields))
        // Saved on purpose: editing its note later asks nothing, bringing another entry to it does.
        try repository.save(transferForm("500").fields, today: today)
        #expect(try !repository.isLikelyDuplicate(transferForm("500").fields, editing: transfer))
        let other = try repository.save(transferForm("7").fields, today: today)
        #expect(try repository.isLikelyDuplicate(transferForm("500").fields, editing: other))

        let expense = try repository.save(expenseForm("90").fields, today: today)
        #expect(try repository.isLikelyDuplicate(expenseForm("90").fields))
        #expect(try !repository.isLikelyDuplicate(expenseForm("90").fields, editing: expense))
    }

    // MARK: Journal

    @Test func journalIsNewestFirstByMonth() throws {
        var older = transferForm("1")
        older.date = Day(rawValue: 20261231)!.date
        let december = try state.repository.save(older.fields, today: today)
        let first = try state.repository.save(expenseForm("2").fields, today: today)
        let second = try state.repository.save(transferForm("3").fields, today: today)

        let months = JournalMonth.months([december, second], [first], matching: "")
        #expect(months.map(\.id) == [202701, 202612])
        #expect(months.flatMap(\.entries) == [.transfer(second), .expense(first), .transfer(december)])
    }

    @Test func searchIgnoresAccentsCapitalsApostrophesAndSpaces() throws {
        var form = expenseForm("350 000")
        form.category = .labour
        form.supplier = "Quincaillerie"
        let entry = JournalEntry.expense(try state.repository.save(form.fields, today: today))
        for found in ["", " ", "verger", "ISSA verger", "main-d'", "quincaillerie", "350000", "350 000", "depense"] {
            #expect(entry.matches(found), "\(found)")
        }
        for missing in ["toiture", "transfert", "351", "verger toiture"] {
            #expect(!entry.matches(missing), "\(missing)")
        }

        var sent = transferForm("500", .eur)
        sent.project = project
        let transfer = JournalEntry.transfer(try state.repository.save(sent.fields, today: today))
        #expect(transfer.matches("verger") && transfer.matches("327979") && transfer.matches("500,00"))
    }

    @Test func searchDeselectsWhatItHidesAndANewEntryClearsIt() throws {
        let entry = JournalEntry.expense(try state.repository.save(expenseForm("5").fields, today: today))
        state.select(entry)
        state.search = "verger"
        #expect(state.entry == entry)
        state.search = "toiture"
        #expect(state.entry == nil)
        state.select(entry)
        #expect(state.search.isEmpty && state.entry == entry && state.destination == .journal)
    }

    @Test func journalSymbolsExist() {
        for symbol in ["arrow.left.arrow.right", "cart", "magnifyingglass", "trash"] {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }
}
