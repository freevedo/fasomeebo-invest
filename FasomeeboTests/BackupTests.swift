import Foundation
import SwiftData
import Testing
@testable import Fasomeebo

@MainActor
final class BackupTests {
    private let container: ModelContainer
    private let repository: Repository
    private let folder: URL
    private let suite = "BackupTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private var now = Day(rawValue: 20270115)!.date
    private let day = Day(rawValue: 20260110)!

    init() throws {
        container = try Store.inMemory()
        repository = Repository(container)
        defaults = UserDefaults(suiteName: suite)!
        folder = FileManager.default.temporaryDirectory.appending(path: suite, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let owner = try repository.seedOwner()
        let manager = try repository.addPerson(name: "Issa", role: .manager, phone: "+226 00")
        let project = try repository.addProject(name: "Verger; nord", kind: .plantation, startDay: day)
        try repository.save(TransferFields(
            day: day, sender: owner, recipient: manager, amount: Money(minor: 150_050, currency: .eur),
            receivedXOF: 984_000, feeMinor: 490, method: .mobileMoney, intendedProject: project, note: "a\r\nb"))
        let expense = try repository.save(ExpenseFields(
            day: day, amountXOF: 350_000, project: project, payer: manager, category: .labour, supplier: "Dit \"Le Bon\""))
        let receipt = Attachment(fileName: "reçu.pdf", mimeType: "application/pdf", data: Data([1, 2, 3]), sha256: Attachment.sha256(of: Data([1, 2, 3])))
        container.mainContext.insert(receipt)
        receipt.expense = expense
        try container.mainContext.save()
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    private func backup() -> Backup { Backup(repository, defaults: defaults, now: { [unowned self] in now }) }

    /// Hidden files included, so that leftovers are seen.
    private func names(in url: URL? = nil) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: (url ?? folder).path).sorted()
    }

    @Test func folderMatchesTheLayoutAndHoldsEverything() throws {
        let written = try backup().export(to: folder)
        #expect(written.lastPathComponent == "Fasomeebo-2027-01-15")
        #expect(try names() == ["Fasomeebo-2027-01-15"])
        #expect(try names(in: written) == ["attachments", "data.json", "expenses.csv", "transfers.csv"])

        let data = try Data(contentsOf: written.appending(path: "data.json"))
        let content = try JSONDecoder().decode(BackupContent.self, from: data)
        #expect(content == (try repository.backupContent()))
        #expect(content.schemaVersion == 1)
        #expect(content.people.count == 2 && content.projects.count == 1)
        #expect(content.transfers.count == 1 && content.expenses.count == 1)
        #expect(content.expenses[0].payer == content.people[1].id)

        let receipt = try #require(content.attachments.first)
        #expect(receipt.expense == content.expenses[0].id)
        #expect(try names(in: written.appending(path: "attachments")) == ["\(receipt.id.uuidString).pdf"])
        #expect(try Data(contentsOf: written.appending(path: "attachments/\(receipt.storedName)")) == Data([1, 2, 3]))
    }

    @Test func spreadsheetsQuoteWhatNeedsIt() throws {
        let content = try repository.backupContent()
        #expect(content.transfersCSV() == "\u{FEFF}date;de;à;montant;devise;reçu FCFA;frais;moyen;projet prévu;note\r\n"
            + "2026-01-10;Moi;Issa;1500,50;EUR;984000;4,90;Mobile money;\"Verger; nord\";\"a\r\nb\"\r\n")
        #expect(content.expensesCSV() == "\u{FEFF}date;projet;catégorie;montant FCFA;payé par;fournisseur;note\r\n"
            + "2026-01-10;\"Verger; nord\";Main-d’œuvre;350000;Issa;\"Dit \"\"Le Bon\"\"\";\r\n")
    }

    @Test func nothingIsOverwritten() throws {
        let first = try backup().export(to: folder)
        let original = try Data(contentsOf: first.appending(path: "data.json"))
        try repository.addPerson(name: "Awa", role: .family)
        #expect(try backup().export(to: folder).lastPathComponent == "Fasomeebo-2027-01-15-2")
        #expect(try backup().export(to: folder).lastPathComponent == "Fasomeebo-2027-01-15-3")
        #expect(try Data(contentsOf: first.appending(path: "data.json")) == original)
    }

    @Test func failedWriteLeavesNothingBehind() throws {
        let attachment = try #require(try repository.attachments().first)
        // No file can have this name, so the write fails after the first files.
        attachment.fileName = "x." + String(repeating: "a", count: 300)
        #expect(throws: (any Error).self) { try backup().export(to: folder) }
        #expect(try names().isEmpty)
    }

    @Test func runsOncePerDayAndSurvivesRelaunch() throws {
        backup().runIfDue()
        #expect(try names().isEmpty)

        let first = backup()
        first.choose(folder)
        #expect(first.failure == nil)
        first.runIfDue()
        #expect(try names() == ["Fasomeebo-2027-01-15"])

        let relaunched = backup()
        #expect(relaunched.folder?.lastPathComponent == folder.lastPathComponent)
        relaunched.runIfDue()
        #expect(try names().count == 1)
        now = Day(rawValue: 20270118)!.date
        relaunched.runIfDue()
        #expect(try names() == ["Fasomeebo-2027-01-15", "Fasomeebo-2027-01-18"])
    }

    @Test func failureIsShownUntilABackupSucceeds() throws {
        let backup = backup()
        backup.choose(folder)
        let last = backup.lastBackup

        now = Day(rawValue: 20270116)!.date
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        backup.runIfDue()
        #expect(backup.failure != nil && backup.lastBackup == last)

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        backup.runIfDue()
        #expect(backup.failure == nil && backup.lastBackup == now)
    }

    @Test func missingFolderIsAFailureNotANewFolder() throws {
        let backup = backup()
        backup.choose(folder)
        try FileManager.default.removeItem(at: folder)
        now = Day(rawValue: 20270116)!.date
        backup.runIfDue()
        #expect(backup.failure != nil)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }
}
