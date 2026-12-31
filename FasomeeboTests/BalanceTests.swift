import Foundation
import SwiftData
import Testing
@testable import Fasomeebo

@MainActor
struct BalanceTests {
    private let state: AppState
    private let owner: Person
    private let manager: Person
    private let project: Project
    private let day = Day(rawValue: 20260110)!

    init() throws {
        state = try AppState(Store.inMemory())
        owner = try state.repository.seedOwner()
        manager = try state.repository.addPerson(name: "Issa", role: .manager)
        project = try state.repository.addProject(name: "Verger", kind: .plantation, startDay: day)
    }

    private func all<T: PersistentModel>(_: T.Type) throws -> [T] {
        try state.container.mainContext.fetch(FetchDescriptor<T>())
    }

    private func balances() throws -> [UUID: PersonBalance]? {
        try Balances.byPerson(all(Transfer.self), all(Expense.self), people: all(Person.self))
    }

    private func send(_ amount: Int64) throws {
        try state.repository.save(TransferFields(
            day: day, sender: owner, recipient: manager, amount: Money(minor: amount, currency: .xof), receivedXOF: amount))
    }

    private func spend(_ amount: Int64, on project: Project) throws {
        try state.repository.save(ExpenseFields(
            day: day, amountXOF: amount, project: project, payer: manager, category: .materials))
    }

    @Test func workedCaseShowsWhatIsHeldAndInvested() throws {
        try send(500_000)
        try spend(350_000, on: project)
        #expect(try balances()?[manager.id] == PersonBalance(receivedXOF: 500_000, spentXOF: 350_000))
        #expect(try balances()?[manager.id]?.heldXOF == 150_000)
        #expect(try ProjectHistory(project, all(Expense.self))?.totalXOF == 350_000)
    }

    @Test func projectTotalLeavesOutOtherProjects() throws {
        let other = try state.repository.addProject(name: "Boutique", kind: .business, startDay: day)
        try spend(10, on: project)
        try spend(7, on: other)
        #expect(try ProjectHistory(project, all(Expense.self))?.totalXOF == 10)
    }

    @Test func archivedPersonStaysListedUntilSettled() throws {
        let settled = try state.repository.addPerson(name: "Awa", role: .family)
        try state.repository.setArchived(true, settled)
        try state.repository.setArchived(true, manager)
        try send(100)
        let sections = PeopleSections(try all(Person.self))
        #expect(try sections.listedArchived(all: false, balances: balances()) == [manager])
        #expect(try sections.listedArchived(all: true, balances: balances()) == [settled, manager])

        try spend(100, on: project)
        #expect(try sections.listedArchived(all: false, balances: balances()).isEmpty)
        // Owed money counts too.
        try spend(1, on: project)
        #expect(try sections.listedArchived(all: false, balances: balances()) == [manager])
    }

    @Test func unreadableEntryGivesNoTotalInsteadOfAWrongOne() throws {
        try spend(10, on: project)
        let expense = try #require(try all(Expense.self).first)
        expense.day = 0
        #expect(try balances() == nil)
        #expect(try ProjectHistory(project, all(Expense.self))?.totalXOF == nil)
    }
}
