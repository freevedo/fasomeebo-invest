import Foundation
import SwiftData
import Testing
@testable import Fasomeebo

@MainActor
struct HistoryTests {
    private let state: AppState
    private let owner: Person
    private let manager: Person
    private let verger: Project
    private let boutique: Project

    init() throws {
        state = try AppState(Store.inMemory())
        owner = try state.repository.seedOwner()
        manager = try state.repository.addPerson(name: "Issa", role: .manager)
        verger = try state.repository.addProject(name: "Verger", kind: .plantation, startDay: Day(rawValue: 20251101)!)
        boutique = try state.repository.addProject(name: "Boutique", kind: .business, startDay: Day(rawValue: 20251101)!)
    }

    @discardableResult
    private func send(_ day: Int, _ amount: Money, fee: Int64 = 0, from sender: Person, to recipient: Person) throws -> Transfer {
        try state.repository.save(TransferFields(
            day: Day(rawValue: day)!, sender: sender, recipient: recipient, amount: amount, receivedXOF: amount.inXOF,
            feeMinor: fee))
    }

    @discardableResult
    private func spend(_ day: Int, _ amount: Int64, on project: Project, by payer: Person) throws -> Expense {
        try state.repository.save(ExpenseFields(
            day: Day(rawValue: day)!, amountXOF: amount, project: project, payer: payer, category: .materials))
    }

    private func francs(_ amount: Int64) -> Money { Money(minor: amount, currency: .xof) }

    private func all<T: PersistentModel>(_: T.Type) throws -> [T] {
        try state.container.mainContext.fetch(FetchDescriptor<T>())
    }

    private func history(_ person: Person) throws -> PersonHistory {
        try PersonHistory(
            transfers: all(Transfer.self).map(TransferEntry.init), expenses: all(Expense.self).map(ExpenseEntry.init),
            personID: person.id)
    }

    @Test func projectMonthsRunFromTheFirstExpenseToTheLast() throws {
        try spend(20251120, 10, on: verger, by: manager)
        try spend(20251105, 5, on: verger, by: owner)
        try spend(20260203, 7, on: verger, by: manager)
        let project = try ProjectHistory(all(Expense.self).map(ExpenseEntry.init))
        #expect(project.totalXOF == 22)
        #expect(project.days == Day(rawValue: 20251105)!...Day(rawValue: 20260203)!)
        #expect(project.months.map(\.id) == [202511, 202512, 202601, 202602])
        #expect(project.months.map(\.totalXOF) == [15, 0, 0, 7])

        // Each bar equals the subtotal of its month in the list.
        let listed = try JournalMonth.months([], all(Expense.self), matching: "")
        #expect(listed.map(\.id) == [202602, 202511] && listed.map(\.spentXOF) == [7, 15])

        let empty = ProjectHistory([])
        #expect(empty.totalXOF == 0 && empty.days == nil && empty.months.isEmpty)
    }

    @Test func signedAmountsAddUpToTheBalance() throws {
        let sent = try send(20260110, Money(minor: 180_000, currency: .eur), fee: 990, from: owner, to: manager)
        let returned = try send(20260320, francs(50_000), fee: 500, from: manager, to: owner)
        let spent = try spend(20260112, 200_000, on: verger, by: manager)
        try spend(20260113, 1, on: boutique, by: owner)

        let issa = try history(manager)
        #expect(issa.changes == [sent.id: 1_180_723, returned.id: -50_500, spent.id: -200_000]
            .merging(issa.changes.filter { $0.value == 0 }) { kept, _ in kept })
        #expect(issa.changes.values.reduce(0, +) == issa.totals.heldXOF)
        #expect(issa.monthEnds[202601] == 980_723 && issa.monthEnds[202603] == 930_223)
        #expect(issa.totals.heldXOF == 930_223)
        #expect(try Balances.byPerson(all(Transfer.self), all(Expense.self), people: all(Person.self))?[manager.id] == issa.totals)

        // The owner's figures include what the transfer cost.
        let mine = try history(owner)
        #expect(mine.totals == PersonBalance(receivedXOF: 50_000, passedOnXOF: 1_187_217, spentXOF: 1))
        #expect(mine.changes[sent.id] == -1_187_217)
    }

    @Test func longHistoryStopsAtTheEndOfAMonth() throws {
        for (month, count) in [(202601, 3), (202602, 2), (202603, 4)] {
            for day in 1...count { try spend(month * 100 + day, 1, on: verger, by: owner) }
        }
        let months = try JournalMonth.months([], all(Expense.self), matching: "")
        #expect(JournalMonth.newest(5, of: months).map(\.id) == [202603, 202602])
        #expect(JournalMonth.newest(4, of: months).map(\.id) == [202603])
        #expect(JournalMonth.newest(50, of: months).count == 3)
        #expect(JournalMonth.count(months) == 9)
    }

    @Test func openedEntryClosesWithItsPage() throws {
        let expense = try spend(20260110, 10, on: verger, by: owner), entry = JournalEntry.expense(expense)
        state.select(.project(verger))
        state.opened = [entry]
        state.project = verger
        #expect(state.opened == [entry])
        state.project = boutique
        #expect(state.opened.isEmpty)

        state.opened = [entry]
        state.destination = .people
        #expect(state.opened.isEmpty)

        state.person = owner
        state.opened = [entry]
        state.delete(entry)
        #expect(state.opened.isEmpty && state.failure == nil)
        #expect(try all(Expense.self).isEmpty)
    }
}
