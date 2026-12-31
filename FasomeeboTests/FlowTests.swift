import Foundation
import Testing
@testable import Fasomeebo

struct FlowTests {
    private let owner = UUID(), issa = UUID(), mariam = UUID(), house = UUID(), school = UUID()
    private let today = Day(rawValue: 20261231)!

    private func transfer(
        _ from: UUID?, _ to: UUID?, _ amount: Int64, fee: Int64 = 0, received: Int64? = nil, day: Int = 20260601
    ) -> TransferEntry {
        TransferEntry(
            id: UUID(), day: Day(rawValue: day)!, senderID: from, recipientID: to, amount: Money(minor: amount, currency: .xof),
            feeMinor: fee, receivedXOF: received ?? amount)
    }

    private func expense(_ payer: UUID?, _ project: UUID?, _ amount: Int64, invested: Bool = true, day: Int = 20260701) -> ExpenseEntry {
        ExpenseEntry(id: UUID(), day: Day(rawValue: day)!, amountXOF: amount, projectID: project, payerID: payer, isInvestment: invested)
    }

    private func overview(_ transfers: [TransferEntry], _ expenses: [ExpenseEntry], _ filter: EntryFilter = EntryFilter()) -> Overview {
        Overview(transfers: transfers, expenses: expenses, ownerID: owner, filter: filter, today: today)
    }

    private func amount(_ flow: Flow, _ source: Flow.Node, _ target: Flow.Node) -> Int64? {
        flow.links.first { $0.source == source && $0.target == target }?.amountXOF
    }

    @Test func workedCase() {
        let flow = overview([transfer(owner, issa, 500_000)], [expense(issa, house, 350_000)]).flow
        #expect(flow.links.count == 3)
        #expect(amount(flow, .owner, .holder(.one(issa))) == 500_000)
        #expect(amount(flow, .holder(.one(issa)), .project(.one(house), isInvestment: true)) == 350_000)
        #expect(amount(flow, .holder(.one(issa)), .held) == 150_000)
    }

    @Test func feesLossesAndGainsAreApart() {
        let flow = overview([transfer(owner, issa, 500_000, fee: 30_000, received: 440_000), transfer(owner, mariam, 100, received: 120)], []).flow
        #expect(amount(flow, .owner, .fees) == 30_000)
        #expect(amount(flow, .owner, .lost) == 60_000)
        #expect(amount(flow, .owner, .holder(.one(issa))) == 440_000)
        #expect(amount(flow, .gain, .holder(.one(mariam))) == 20)
        #expect(flow.totalXOF(.owner) == 530_100)
    }

    @Test func moneyNeverGoesBackwards() {
        let transfers = [
            transfer(owner, issa, 600), transfer(issa, mariam, 250), transfer(mariam, issa, 40), transfer(issa, owner, 70),
        ]
        let flow = overview(transfers, [expense(mariam, school, 300, invested: false)]).flow
        #expect(flow.holders[.one(mariam)]?.isSecond == true && flow.holders[.one(issa)]?.isSecond == false)
        #expect(amount(flow, .holder(.one(issa)), .holder(.one(mariam))) == 250)
        #expect(amount(flow, .holder(.one(mariam)), .to(.one(issa))) == 40)
        #expect(amount(flow, .from(.one(mariam)), .holder(.one(issa))) == 40)
        #expect(amount(flow, .holder(.one(issa)), .returned) == 70)
        #expect(amount(flow, .advance, .holder(.one(mariam))) == 90)
        #expect(flow.owedAtEnd == [mariam])

        let mine = overview(transfers, [], EntryFilter(personID: owner)).flow
        #expect(mine.links == [.init(source: .owner, target: .to(.one(issa)), amountXOF: 600)])
        #expect(mine.returnedXOF == 70 && mine.returnedBy == [issa])
    }

    @Test func aPeriodStartsWithWhatWasHeldOrOwed() {
        let june = EntryFilter(period: .custom(Day(rawValue: 20260601)!...Day(rawValue: 20260630)!))
        let flow = overview(
            [transfer(owner, issa, 900, day: 20260501), transfer(owner, mariam, 80)],
            [expense(mariam, house, 50, day: 20260502), expense(issa, house, 300, day: 20260610)], june).flow
        #expect(amount(flow, .opening, .holder(.one(issa))) == 900)
        #expect(amount(flow, .holder(.one(issa)), .held) == 600)
        #expect(amount(flow, .holder(.one(mariam)), .alreadyOwed) == 50)
        #expect(amount(flow, .holder(.one(mariam)), .held) == 30)
        // Balances alone are not a movement.
        let august = EntryFilter(period: .custom(Day(rawValue: 20260801)!...Day(rawValue: 20260831)!))
        #expect(overview([transfer(owner, issa, 900)], [], august).flow.isEmpty)
    }

    @Test func aProjectShowsOnlyItsPayers() {
        let flow = overview(
            [transfer(owner, issa, 900)], [expense(issa, house, 300), expense(owner, house, 20), expense(issa, school, 5)],
            EntryFilter(projectID: house)).flow
        #expect(flow.links.count == 2)
        #expect(amount(flow, .payer(.one(issa)), .project(.one(house), isInvestment: true)) == 300)
        #expect(amount(flow, .owner, .project(.one(house), isInvestment: true)) == 20)
    }

    /// The acceptance rule of the chart, on 300 made-up entries that mix every case, for every combination of filters.
    @Test(arguments: [3, 7, 12]) func totalsMatchTheBalancesAndWidthsAreProportional(peopleCount: Int) {
        var random = Generator(state: UInt64(peopleCount))
        let people = (0..<peopleCount).map { _ in UUID() }, projects = (0..<peopleCount + 2).map { _ in UUID() }
        let everyone: [UUID?] = [owner, owner, owner, nil] + people
        func day() -> Int { 20260001 + Int.random(in: 1...12, using: &random) * 100 + Int.random(in: 0..<28, using: &random) }
        var transfers: [TransferEntry] = [], expenses: [ExpenseEntry] = []
        for _ in 0..<150 {
            let from = everyone.randomElement(using: &random)!, to = everyone.randomElement(using: &random)!
            if from != to {
                let money = Money(minor: .random(in: 1...90_000, using: &random), currency: Bool.random(using: &random) ? .eur : .xof)
                let received = money.inXOF + [0, 0, 0, -money.inXOF / 5, 700].randomElement(using: &random)!
                transfers.append(TransferEntry(
                    id: UUID(), day: Day(rawValue: day())!, senderID: from, recipientID: to, amount: money,
                    feeMinor: .random(in: 0...300, using: &random), receivedXOF: received))
            }
            let project = Int.random(in: 0..<projects.count, using: &random)
            expenses.append(expense(
                everyone.randomElement(using: &random)!, project == 0 ? nil : projects[project], .random(in: 1...200_000, using: &random),
                invested: project % 3 != 1, day: day()))
        }
        #expect(transfers.contains { $0.paidXOF != $0.amount.inXOF + Balances.fees([$0]) }, "No rounding case")

        let summer = Day(rawValue: 20260601)!...Day(rawValue: 20260831)!
        for period in [EntryFilter.Period.all, .custom(summer), .thisMonth] {
            for project in [nil, projects[1], projects[2]] {
                for person in [nil, owner] + people.map(Optional.some) {
                    let shown = overview(transfers, expenses, EntryFilter(period: period, projectID: project, personID: person))
                    for flow in [shown.flow, shown.fullFlow] where !flow.isEmpty {
                        check(flow, shown, hasTransfers: project == nil, isForOwner: person == owner)
                        for (width, isNarrow) in [(900.0, false), (520, true)] {
                            check(FlowLayout(flow, width: width, isNarrow: isNarrow, isStacked: false), of: flow)
                        }
                    }
                }
            }
        }
    }

    private func check(_ flow: Flow, _ shown: Overview, hasTransfers: Bool, isForOwner: Bool) {
        func arriving(_ isKept: (Flow.Node) -> Bool) -> Int64 { flow.links.filter { isKept($0.target) }.reduce(0) { $0 + $1.amountXOF } }
        #expect(arriving { if case .project(_, true) = $0 { true } else { false } } == shown.investedXOF)
        #expect(arriving { if case .project(_, false) = $0 { true } else { false } } == Balances.spent(shown.support))
        guard hasTransfers else { return }
        #expect(flow.inXOF(.fees) == shown.feesXOF)
        #expect(flow.inXOF(.held) == shown.heldXOF)
        #expect(flow.outXOF(.advance) == shown.owedXOF)
        for party in flow.holders.keys {
            let node = Flow.Node.holder(party)
            #expect(flow.inXOF(node) == flow.outXOF(node) + (flow.rounding[node] ?? 0))
        }
        #expect(flow.bySource.flatMap(\.links).count == flow.links.count)
    }

    private func check(_ layout: FlowLayout, of flow: Flow) {
        #expect(layout.scale > 0 && layout.scale.isFinite)
        for ribbon in layout.ribbons {
            #expect(abs(ribbon.height - layout.scale * CGFloat(ribbon.link.amountXOF)) < 0.001)
            #expect(zip(ribbon.top, ribbon.top.dropFirst()).allSatisfy { $0.x <= $1.x })
        }
        for (node, bar) in layout.bars {
            #expect(abs(bar.rect.height - layout.scale * CGFloat(max(flow.inXOF(node), flow.outXOF(node)))) < 0.001)
            #expect(bar.rect.minY >= -0.001 && bar.rect.maxY <= layout.height + 0.001)
        }
        // Bars and their names never overlap.
        for column in layout.columns {
            let bars = layout.bars.values.filter { $0.column == column }.sorted { $0.rect.minY < $1.rect.minY }
            for (upper, lower) in zip(bars, bars.dropFirst()) {
                #expect(column == 3 ? lower.midY - upper.midY > 18.9 : lower.rect.minY - upper.rect.maxY > 18.9)
            }
            if column < 3, let first = bars.first { #expect(first.rect.minY > 18.9) }
        }
    }

    /// Always the same numbers, so that a failure can be repeated.
    private struct Generator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
