import Foundation
import Testing
@testable import Fasomeebo

struct DomainTests {
    private let owner = UUID(), manager = UUID(), employee = UUID(), project = UUID()
    private let today = Day(rawValue: 20270115)!

    private func transfer(
        from sender: UUID?, to recipient: UUID?, _ amount: Money, received: Int64? = nil, fee: Int64 = 0,
        day: Int = 20270110
    ) -> TransferEntry {
        TransferEntry(
            id: UUID(), day: Day(rawValue: day)!, senderID: sender, recipientID: recipient, amount: amount,
            feeMinor: fee, receivedXOF: received ?? amount.inXOF)
    }

    private func expense(
        by payer: UUID?, _ amount: Int64, investment: Bool = true, day: Int = 20270110
    ) -> ExpenseEntry {
        ExpenseEntry(
            id: UUID(), day: Day(rawValue: day)!, amountXOF: amount, projectID: project, payerID: payer,
            isInvestment: investment)
    }

    private func xof(_ amount: Int64) -> Money { Money(minor: amount, currency: .xof) }

    // MARK: Conversion

    @Test(arguments: [
        (50_000, 327_979),  // 327,978.5 rounds up
        (100, 656),
        (1, 7),
        (0, 0),
        (100_000_000, 655_957_000),
    ] as [(Int64, Int64)])
    func eurosConvertAtParityRoundedHalfUp(cents: Int64, francs: Int64) {
        #expect(Conversion.xof(fromEuroCents: cents) == francs)
    }

    @Test func absurdAmountIsClampedInsteadOfCrashing() {
        #expect(Conversion.xof(fromEuroCents: .max) == .max)
    }

    // MARK: Days

    @Test(arguments: [20270230, 20271301, 20270100, 0, -20270101, 270115])
    func impossibleDaysAreRefused(raw: Int) {
        #expect(Day(rawValue: raw) == nil)
    }

    @Test func leapDayIsAccepted() {
        #expect(Day(rawValue: 20280229)?.rawValue == 20280229)
    }

    @Test func dayDependsOnTheTimeZoneOnlyWhenRead() {
        let instant = Date(timeIntervalSince1970: 1_800_055_800)  // 2027-01-15 23:30 UTC
        #expect(Day(instant, in: TimeZone(identifier: "Africa/Ouagadougou")!).rawValue == 20270115)
        #expect(Day(instant, in: TimeZone(identifier: "Europe/Berlin")!).rawValue == 20270116)
    }

    // MARK: Balances and invested

    @Test func workedCase_managerHoldsWhatIsNotSpent() {
        let transfers = [transfer(from: owner, to: manager, xof(500_000))]
        let expenses = [expense(by: manager, 350_000)]

        #expect(Balances.invested(expenses) == 350_000)
        #expect(Balances.byPerson(transfers: transfers, expenses: expenses, ownerID: owner)[manager]?.heldXOF == 150_000)
    }

    @Test func handoversAndRefundsAreOrdinaryTransfers() {
        let transfers = [
            transfer(from: owner, to: manager, xof(500_000)),
            transfer(from: manager, to: employee, xof(100_000)),
            transfer(from: employee, to: owner, xof(40_000)),
        ]
        let balances = Balances.byPerson(transfers: transfers, expenses: [], ownerID: owner)

        #expect(balances[manager]?.heldXOF == 400_000)
        #expect(balances[employee]?.heldXOF == 60_000)
    }

    @Test func balanceIsNegativeWhenThePersonAdvancedMoney() {
        let balances = Balances.byPerson(transfers: [], expenses: [expense(by: manager, 20_000)], ownerID: owner)
        #expect(balances[manager]?.heldXOF == -20_000)
    }

    @Test func ownerHasNoBalanceButTheirExpensesAreInvested() {
        let expenses = [expense(by: owner, 80_000)]
        #expect(Balances.byPerson(transfers: [], expenses: expenses, ownerID: owner).isEmpty)
        #expect(Balances.invested(expenses) == 80_000)
    }

    @Test func recipientHoldsWhatArrivedNotTheParityValue() {
        let sent = transfer(from: owner, to: manager, Money(minor: 50_000, currency: .eur), received: 325_000)
        #expect(Balances.byPerson(transfers: [sent], expenses: [], ownerID: owner)[manager]?.heldXOF == 325_000)
    }

    @Test func feesAreReportedApartAndHeldByNobody() {
        let transfers = [
            transfer(from: owner, to: manager, Money(minor: 50_000, currency: .eur), received: 300_000, fee: 200),
            transfer(from: manager, to: employee, xof(100_000), fee: 1_000),
        ]
        let balances = Balances.byPerson(transfers: transfers, expenses: [], ownerID: owner)

        #expect(Balances.fees(transfers) == 1_312 + 1_000)
        #expect(balances[manager]?.heldXOF == 199_000)
        #expect(balances[employee]?.heldXOF == 100_000)
    }

    @Test func familySupportIsSpentButNotInvested() {
        let expenses = [expense(by: manager, 30_000, investment: false), expense(by: manager, 50_000)]
        #expect(Balances.invested(expenses) == 50_000)
        #expect(Balances.byPerson(transfers: [], expenses: expenses, ownerID: owner)[manager]?.spentXOF == 80_000)
    }

    // MARK: Validation

    @Test func validEntriesHaveNoIssue() {
        #expect(Validation.issues(in: transfer(from: owner, to: manager, xof(1), day: 20270115), today: today).isEmpty)
        #expect(Validation.issues(in: expense(by: manager, 1, day: 20270115), today: today).isEmpty)
    }

    @Test func everyTransferIssueIsReported() {
        let bad = transfer(from: owner, to: owner, xof(0), received: 0, fee: -1, day: 20270116)
        #expect(Validation.issues(in: bad, today: today)
            == [.amountNotPositive, .receivedNotPositive, .feeNegative, .senderIsRecipient, .dayInFuture])
        #expect(Validation.issues(in: transfer(from: nil, to: nil, xof(1)), today: today)
            == [.missingSender, .missingRecipient])
        #expect(Validation.issues(in: transfer(from: owner, to: manager, xof(.max)), today: today) == [.amountTooLarge])
    }

    @Test func everyExpenseIssueIsReported() {
        var bad = expense(by: nil, 0, day: 20270116)
        bad.projectID = nil
        #expect(Validation.issues(in: bad, today: today)
            == [.amountNotPositive, .missingProject, .missingPayer, .dayInFuture])
        #expect(Validation.issues(in: expense(by: manager, .max), today: today) == [.amountTooLarge])
    }

    @Test func duplicateNeedsSameDayAmountAndPerson() {
        let first = transfer(from: owner, to: manager, xof(5_000))
        #expect(Validation.isLikelyDuplicate(transfer(from: owner, to: manager, xof(5_000)), among: [first]))
        #expect(!Validation.isLikelyDuplicate(first, among: [first]))
        #expect(!Validation.isLikelyDuplicate(transfer(from: owner, to: employee, xof(5_000)), among: [first]))
        #expect(!Validation.isLikelyDuplicate(transfer(from: owner, to: manager, xof(5_001)), among: [first]))

        let paid = expense(by: manager, 5_000)
        #expect(Validation.isLikelyDuplicate(expense(by: manager, 5_000), among: [paid]))
        #expect(!Validation.isLikelyDuplicate(expense(by: manager, 5_000, day: 20270111), among: [paid]))
    }

    @Test func unknownStoredKindReadsAsOther() {
        #expect(ExpenseCategory(stored: "spaceship") == .other)
        #expect(ExpenseCategory(stored: "labour") == .labour)
    }
}
