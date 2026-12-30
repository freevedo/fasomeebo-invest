import Foundation
import Testing
@testable import Fasomeebo

struct OverviewTests {
    private let owner = UUID(), issa = UUID(), awa = UUID()
    private let orchard = UUID(), shop = UUID(), school = UUID()
    private let today = Day(rawValue: 20270115)!
    private let transfers: [TransferEntry]
    private let expenses: [ExpenseEntry]

    init() {
        func day(_ raw: Int) -> Day { Day(rawValue: raw)! }
        func transfer(_ raw: Int, _ from: UUID, _ to: UUID, _ amount: Int64, fee: Int64 = 0) -> TransferEntry {
            TransferEntry(
                id: UUID(), day: day(raw), senderID: from, recipientID: to, amount: Money(minor: amount, currency: .xof),
                feeMinor: fee, receivedXOF: amount)
        }
        func expense(
            _ raw: Int, _ project: UUID, _ payer: UUID, _ amount: Int64, _ category: ExpenseCategory, invested: Bool = true
        ) -> ExpenseEntry {
            ExpenseEntry(
                id: UUID(), day: day(raw), amountXOF: amount, projectID: project, payerID: payer, isInvestment: invested,
                category: category)
        }
        transfers = [
            transfer(20260110, owner, issa, 500_000, fee: 1_000), transfer(20260301, issa, awa, 100_000, fee: 500),
            transfer(20270105, owner, issa, 50_000),
        ]
        expenses = [
            expense(20260120, orchard, issa, 200_000, .labour), expense(20260120, shop, issa, 30_000, .materials),
            expense(20260315, orchard, awa, 120_000, .materials), expense(20260401, school, awa, 5_000, .contribution, invested: false),
            expense(20270110, shop, owner, 40_000, .labour),
        ]
    }

    private func overview(_ filter: EntryFilter = EntryFilter()) -> Overview {
        Overview(transfers: transfers, expenses: expenses, ownerID: owner, filter: filter, today: today)
    }

    @Test func withoutFilterEverythingCounts() {
        let all = overview()
        #expect(all.days == Day(rawValue: 20260110)!...today)
        #expect(all.investedXOF == 390_000)
        #expect(all.investedLastMonthXOF == 40_000)
        #expect(all.feesXOF == 1_500)
        #expect(all.heldXOF == 219_500 && all.owedXOF == 25_000)
        #expect(all.balances.map(\.personID) == [issa, awa])
        #expect(all.cumulative.map(\.totalXOF) == [230_000, 350_000, 390_000])
        #expect(all.months.count == 13)
        #expect(all.months[0].projects == [.init(key: orchard, amountXOF: 200_000), .init(key: shop, amountXOF: 30_000)])
        #expect(Overview.shares(all.investments, by: \.category) == [.init(key: .labour, amountXOF: 240_000), .init(key: .materials, amountXOF: 150_000)])
        #expect(all.support.map(\.amountXOF) == [5_000])
    }

    @Test func balancesAreThoseOfTheLastDayWhateverTheProject() {
        let january = Day(rawValue: 20260101)!...Day(rawValue: 20260131)!
        var filter = EntryFilter(period: .custom(january), projectID: shop)
        #expect(overview(filter).heldXOF == 270_000)
        #expect(overview(filter).investedXOF == 30_000)
        #expect(overview(filter).feesXOF == 1_000)

        // Entries before the period still count in a balance.
        filter = EntryFilter(period: .thisMonth, personID: awa)
        #expect(overview(filter).owedXOF == 25_000 && overview(filter).heldXOF == 0)
        #expect(overview(filter).investedXOF == 0 && overview(filter).feesXOF == 0)

        #expect(overview(EntryFilter(personID: owner)).balances.isEmpty)
        #expect(overview(EntryFilter(personID: owner)).feesXOF == 1_000)
    }

    @Test func periodsEndToday() {
        func days(_ period: EntryFilter.Period) -> ClosedRange<Day>? { EntryFilter(period: period).days(today: today) }
        #expect(days(.all) == nil)
        #expect(days(.thisMonth) == Day(rawValue: 20270101)!...today)
        #expect(days(.thisYear) == Day(rawValue: 20270101)!...today)
        #expect(days(.last12Months) == Day(rawValue: 20260201)!...today)
        #expect(days(.custom(Day(rawValue: 20261201)!...Day(rawValue: 20271231)!)) == Day(rawValue: 20261201)!...today)
        let future = Day(rawValue: 20280101)!
        #expect(days(.custom(future...Day(rawValue: 20280201)!)) == future...future)
        #expect(Day(rawValue: 20271231)!.startOfMonth(monthsBack: 11) == Day(rawValue: 20270101)!)
    }

    /// The acceptance rule of the screen, for every combination of filters.
    @Test func chartsEqualTheJournalForAnyFilter() {
        let periods: [EntryFilter.Period] = [
            .all, .thisMonth, .thisYear, .last12Months, .custom(Day(rawValue: 20260115)!...Day(rawValue: 20260315)!),
        ]
        for period in periods {
            for project in [nil, orchard, shop, school] {
                for person in [nil, owner, issa, awa] {
                    let filter = EntryFilter(period: period, projectID: project, personID: person)
                    let shown = overview(filter)
                    let listed = expenses.filter {
                        filter.includes(day: $0.day.rawValue, projectID: $0.projectID, people: [$0.payerID], today: today)
                    }
                    let journal = listed.filter(\.isInvestment).reduce(0) { $0 + $1.amountXOF }
                    #expect(shown.investedXOF == journal)
                    #expect(shown.cumulative.last?.totalXOF ?? 0 == journal)
                    #expect(shown.months.reduce(0) { $0 + $1.totalXOF } == journal)
                    #expect(shown.months.flatMap(\.projects).reduce(0) { $0 + $1.amountXOF } == journal)
                    #expect(Overview.shares(shown.investments, by: \.projectID).reduce(0) { $0 + $1.amountXOF } == journal)
                    #expect(Overview.shares(shown.investments, by: \.category).reduce(0) { $0 + $1.amountXOF } == journal)
                    #expect(shown.investments.count + shown.support.count == listed.count)
                }
            }
        }
    }

    @Test func emptyJournal() {
        let empty = Overview(transfers: [], expenses: [], ownerID: owner, filter: EntryFilter(), today: today)
        #expect(empty.days == today...today && empty.months.count == 1)
        #expect(empty.investedXOF == 0 && empty.balances.isEmpty && empty.cumulative.isEmpty)
    }

    @Test(arguments: [(655_957, 100_000), (327_979, 50_000), (1, 0), (4, 1), (-655_957, -100_000), (0, 0)] as [(Int64, Int64)])
    func francsAreShownInEuros(francs: Int64, cents: Int64) {
        #expect(Conversion.euroCents(fromXOF: francs) == cents)
    }
}
