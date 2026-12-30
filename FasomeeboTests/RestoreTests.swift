import Foundation
import SwiftData
import Testing
@testable import Fasomeebo

@MainActor
final class RestoreTests {
    private let folder: URL
    private let day = Day(rawValue: 20260110)!

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "RestoreTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// Every field filled at least once, with values this version cannot read, and a receipt stored outside the database.
    private func filled() throws -> Repository {
        let container = try Store.onDisk(url: folder.appending(path: "original.store"))
        let context = container.mainContext
        let repository = Repository(container)
        let owner = try repository.seedOwner()
        try repository.update(owner, name: "Freddy", role: .owner, phone: "1", note: "n")
        let manager = try repository.addPerson(name: "Issa", role: .manager, phone: "+226 00", note: "note")
        let former = try repository.addPerson(name: "Awa", role: .family)
        former.roleRaw = "cousin"
        try repository.setArchived(true, former)
        let project = try repository.addProject(name: "Verger", kind: .plantation, startDay: day)
        try repository.update(
            project, name: "Verger", kind: .plantation, status: .paused, startDay: day, isInvestment: false,
            location: "Koudougou", details: "2 ha")
        try repository.setArchived(true, project)
        let transfer = try repository.save(TransferFields(
            day: day, sender: owner, recipient: manager, amount: Money(minor: 150_050, currency: .eur),
            receivedXOF: 984_000, feeMinor: 490, method: .mobileMoney, intendedProject: project, note: "a\r\nb"))
        let expense = try repository.save(ExpenseFields(
            day: day, amountXOF: 350_000, project: project, payer: manager, category: .labour, supplier: "S", note: "n"))
        let files = [Data([1, 2, 3]), Data((0..<400_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })]
        for (index, data) in files.enumerated() {
            let receipt = Attachment(
                fileName: "\(index).pdf", mimeType: "application/pdf", data: data, sha256: Attachment.sha256(of: data))
            context.insert(receipt)
            if index == 0 { receipt.expense = expense } else { receipt.transfer = transfer }
        }
        try context.save()
        return repository
    }

    private func written(_ repository: Repository) throws -> URL {
        try BackupFolder.write(repository.backupContent(), attachments: repository.attachments(), into: folder, on: day)
    }

    private func empty() throws -> Repository {
        let repository = Repository(try Store.inMemory())
        try repository.seedOwner()
        return repository
    }

    /// Rewrites data.json, as damage or a hand edit would.
    private func edit(_ backup: URL, _ change: (inout BackupContent) -> Void) throws {
        let file = backup.appending(path: "data.json")
        var content = try JSONDecoder().decode(BackupContent.self, from: Data(contentsOf: file))
        change(&content)
        try content.json().write(to: file)
    }

    @Test func exportWipeRestoreGivesIdenticalData() throws {
        let original = try filled()
        let backup = try CheckedBackup(folder: written(original))
        let url = folder.appending(path: "restored.store")
        func restore() throws {
            let repository = Repository(try Store.onDisk(url: url))
            try repository.seedOwner()
            try repository.restore(backup)
        }
        try restore()

        // Read back from the disk, as after a relaunch.
        let restored = Repository(try Store.onDisk(url: url))
        try restored.seedOwner()
        #expect(try restored.backupContent() == original.backupContent())
        #expect(try restored.attachments().map(\.data) == original.attachments().map(\.data))
    }

    @Test func onlyAnEmptyAppIsRestored() throws {
        let backup = try CheckedBackup(folder: written(filled()))
        let used = try empty()
        try used.addPerson(name: "Mariam", role: .employee)
        let before = try used.backupContent()
        #expect(throws: RestoreError.notEmpty) { try used.restore(backup) }
        #expect(try used.backupContent() == before)

        let repository = try empty()
        try repository.restore(backup)
        #expect(throws: RestoreError.notEmpty) { try repository.restore(backup) }
    }

    @Test func damagedOrMissingReceiptIsRefused() throws {
        let backup = try written(filled())
        let content = try JSONDecoder().decode(BackupContent.self, from: Data(contentsOf: backup.appending(path: "data.json")))
        let receipt = try #require(content.attachments.first)
        let file = backup.appending(path: "attachments").appending(path: receipt.storedName)
        try Data([1, 2, 4]).write(to: file)
        #expect(throws: RestoreError.damagedAttachment(receipt.fileName)) { try CheckedBackup(folder: backup) }
        try FileManager.default.removeItem(at: file)
        #expect(throws: RestoreError.damagedAttachment(receipt.fileName)) { try CheckedBackup(folder: backup) }
    }

    @Test func otherFoldersAndNewerVersionsAreRefused() throws {
        #expect(throws: RestoreError.notABackup) { try CheckedBackup(folder: folder) }
        let backup = try written(filled())
        // Only the version is readable, as in a format that has changed.
        try Data(#"{"schemaVersion": 2}"#.utf8).write(to: backup.appending(path: "data.json"))
        #expect(throws: RestoreError.newerVersion) { try CheckedBackup(folder: backup) }
        try Data("{".utf8).write(to: backup.appending(path: "data.json"))
        #expect(throws: RestoreError.damaged) { try CheckedBackup(folder: backup) }
    }

    @Test func inconsistentDataIsRefused() throws {
        let repository = try filled()
        let changes: [(inout BackupContent) -> Void] = [
            { $0.people.removeAll { $0.name == "Issa" } },
            { $0.people.removeAll { $0.role == "owner" } },
            { $0.people[1].role = "owner" },
            { $0.projects.append($0.projects[0]) },
            { $0.expenses[0].amountXOF = .max },
            { $0.expenses.removeAll() },
        ]
        for change in changes {
            let backup = try written(repository)
            try edit(backup, change)
            #expect(throws: RestoreError.damaged) { try CheckedBackup(folder: backup) }
        }
    }

    /// The fixture was written by v0.1.0: installing a new version must keep its data.
    @Test func databaseOfTheFirstReleaseStillOpens() throws {
        let fixture = try #require(Bundle(for: RestoreTests.self).url(forResource: "schema-v1", withExtension: "store"))
        let copy = folder.appending(path: "v1.store")
        try FileManager.default.copyItem(at: fixture, to: copy)

        let repository = Repository(try Store.onDisk(url: copy))
        let content = try repository.backupContent()
        #expect(content.people.map(\.name) == ["Moi", "Issa"] && content.people[1].phone == "+226 00")
        #expect(content.projects.map(\.name) == ["Verger"])
        #expect(content.transfers.map(\.receivedXOF) == [500_000])
        #expect(content.transfers[0].sender == content.people[0].id)
        #expect(content.expenses.map(\.amountXOF) == [350_000])
        #expect(content.attachments[0].expense == content.expenses[0].id)
        #expect(try repository.attachments().map(\.data) == [Data([1, 2, 3])])
    }
}
