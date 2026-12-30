import Foundation
import SwiftData
import Testing
@testable import Fasomeebo

@MainActor
struct RepositoryTests {
    private let container: ModelContainer
    private let repository: Repository
    private let day = Day(rawValue: 20270110)!
    private let today = Day(rawValue: 20270115)!

    init() throws {
        container = try Store.inMemory()
        repository = Repository(container)
    }

    private func xof(_ amount: Int64) -> Money { Money(minor: amount, currency: .xof) }

    private func count<T: PersistentModel>(_: T.Type) throws -> Int {
        try container.mainContext.fetchCount(FetchDescriptor<T>())
    }

    @Test func ownerIsSeededOnce() throws {
        let first = try repository.seedOwner()
        #expect(try repository.seedOwner().id == first.id)
        #expect(try count(Person.self) == 1)
    }

    @Test func ownerIsFixed() throws {
        let owner = try repository.seedOwner()
        let manager = try repository.addPerson(name: "Awa", role: .manager)

        #expect(throws: RepositoryError.ownerIsFixed) { try repository.addPerson(name: "X", role: .owner) }
        #expect(throws: RepositoryError.ownerIsFixed) { try repository.delete(owner) }
        #expect(throws: RepositoryError.ownerIsFixed) { try repository.setArchived(true, owner) }
        #expect(throws: RepositoryError.ownerIsFixed) {
            try repository.update(owner, name: "X", role: .family, phone: nil, note: nil)
        }
        #expect(throws: RepositoryError.ownerIsFixed) {
            try repository.update(manager, name: "Awa", role: .owner, phone: nil, note: nil)
        }
    }

    @Test func recordsSurviveRelaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "test.store")

        func firstLaunch() throws {
            let repository = Repository(try Store.onDisk(url: url))
            let owner = try repository.seedOwner()
            let manager = try repository.addPerson(name: "Awa", role: .manager)
            let project = try repository.addProject(name: "Verger", kind: .plantation, startDay: day)
            try repository.save(
                TransferFields(day: day, sender: owner, recipient: manager, amount: xof(500_000), receivedXOF: 500_000),
                today: today)
            try repository.save(
                ExpenseFields(day: day, amountXOF: 350_000, project: project, payer: manager, category: .materials),
                today: today)
        }
        try firstLaunch()

        let relaunched = Repository(try Store.onDisk(url: url))
        let owner = try relaunched.seedOwner()
        let expenses = try relaunched.expenseEntries()
        let balances = Balances.byPerson(
            transfers: try relaunched.transferEntries(), expenses: expenses, ownerID: owner.id)
        #expect(Balances.invested(expenses) == 350_000)
        #expect(balances.values.map(\.heldXOF) == [150_000])
    }

    @Test func personOrProjectWithEntriesCanOnlyBeArchived() throws {
        let manager = try repository.addPerson(name: "Awa", role: .manager)
        let project = try repository.addProject(name: "Verger", kind: .plantation, startDay: day)
        let expense = try repository.save(
            ExpenseFields(day: day, amountXOF: 1_000, project: project, payer: manager, category: .labour), today: today)

        #expect(throws: RepositoryError.hasEntries) { try repository.delete(manager) }
        #expect(throws: RepositoryError.hasEntries) { try repository.delete(project) }
        try repository.setArchived(true, manager)
        try repository.setArchived(true, project)
        #expect(manager.isArchived && project.isArchived)

        try repository.delete(expense)
        try repository.delete(manager)
        try repository.delete(project)
        #expect(try count(Person.self) == 0)
        #expect(try count(Project.self) == 0)
    }

    @Test func deletingAnEntryDeletesItsAttachmentsOnly() throws {
        let owner = try repository.seedOwner()
        let manager = try repository.addPerson(name: "Awa", role: .manager)
        let project = try repository.addProject(name: "Verger", kind: .plantation, startDay: day)
        let transfer = try repository.save(
            TransferFields(day: day, sender: owner, recipient: manager, amount: xof(9), receivedXOF: 9), today: today)
        let expense = try repository.save(
            ExpenseFields(day: day, amountXOF: 9, project: project, payer: manager, category: .labour), today: today)
        for index in 0..<2 {
            let attachment = Attachment(fileName: "\(index).pdf", mimeType: "application/pdf", data: Data([1]), sha256: "")
            container.mainContext.insert(attachment)
            if index == 0 { attachment.transfer = transfer } else { attachment.expense = expense }
        }
        try container.mainContext.save()

        try repository.delete(transfer)
        #expect(try count(Attachment.self) == 1)
        try repository.delete(expense)
        #expect(try count(Attachment.self) == 0)
        #expect(try count(Person.self) == 2)
        #expect(try count(Project.self) == 1)
    }

    @Test func invalidEditLeavesTheStoredEntryUntouched() throws {
        let manager = try repository.addPerson(name: "Awa", role: .manager)
        let project = try repository.addProject(name: "Verger", kind: .plantation, startDay: day)
        var fields = ExpenseFields(day: day, amountXOF: 1_000, project: project, payer: manager, category: .labour)
        let expense = try repository.save(fields, today: today)

        fields.amountXOF = 0
        #expect(throws: ValidationError(issues: [.amountNotPositive])) {
            try repository.save(fields, to: expense, today: today)
        }
        #expect(expense.amountXOF == 1_000)

        fields.amountXOF = 2_000
        try repository.save(fields, to: expense, today: today)
        #expect(try repository.expenseEntries().map(\.amountXOF) == [2_000])
    }

    @Test func blankNamesAreRefused() {
        #expect(throws: ValidationError(issues: [.missingName])) { try repository.addPerson(name: " \n", role: .family) }
    }

    @Test func unreadableCurrencyIsReportedNotGuessed() throws {
        let transfer = Transfer()
        transfer.currencyRaw = "USD"
        container.mainContext.insert(transfer)
        #expect(throws: UnreadableEntry.self) { try repository.transferEntries() }
    }

    /// docs/adr/0001-cloudkit-compatible-model.md
    @Test func schemaStaysCloudKitCompatible() {
        for entity in Schema(versionedSchema: SchemaV1.self).entities {
            #expect(entity.uniquenessConstraints.isEmpty)
            for attribute in entity.attributes {
                #expect(attribute.isOptional || attribute.defaultValue != nil, "\(entity.name).\(attribute.name)")
            }
            for relationship in entity.relationships {
                #expect(relationship.isOptional, "\(entity.name).\(relationship.name)")
                #expect(relationship.inverseName != nil, "\(entity.name).\(relationship.name)")
                #expect(relationship.deleteRule != .deny, "\(entity.name).\(relationship.name)")
            }
        }
    }
}
