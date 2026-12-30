import CryptoKit
import Foundation

enum RestoreError: LocalizedError, Equatable {
    case notABackup, newerVersion, damaged, damagedAttachment(String), notEmpty

    var errorDescription: String? {
        switch self {
        case .notABackup:
            String(localized: "Ce dossier n’est pas une sauvegarde. Choisissez un dossier dont le nom commence par Fasomeebo, suivi d’une date.")
        case .newerVersion:
            String(localized: "Cette sauvegarde vient d’une version plus récente de l’app. Mettez l’app à jour.")
        case .damaged:
            String(localized: "Cette sauvegarde est endommagée. Rien n’a été restauré.")
        case .damagedAttachment(let name):
            String(localized: "Le justificatif «\u{00A0}\(name)\u{00A0}» est absent ou endommagé dans cette sauvegarde. Rien n’a été restauré.")
        case .notEmpty:
            String(localized: "L’app contient déjà des données. Une sauvegarde ne peut être restaurée que dans une app vide.")
        }
    }
}

/// A backup folder, read and fully checked before anything is written to the database.
struct CheckedBackup {
    let name: String
    let content: BackupContent
    /// By attachment id.
    let files: [UUID: Data]

    init(folder: URL) throws {
        let dataFile = folder.appending(path: BackupFolder.dataFile)
        guard FileManager.default.fileExists(atPath: dataFile.path) else { throw RestoreError.notABackup }
        let data = try Data(contentsOf: dataFile)
        // The version comes first: the rest of a newer format may not decode at all.
        struct Version: Decodable { var schemaVersion: Int }
        guard let version = try? JSONDecoder().decode(Version.self, from: data) else { throw RestoreError.damaged }
        guard version.schemaVersion <= BackupContent.currentVersion else { throw RestoreError.newerVersion }
        guard let content = try? JSONDecoder().decode(BackupContent.self, from: data), content.isConsistent else {
            throw RestoreError.damaged
        }

        // shortcut: all receipts in memory and on the main thread, stream them if backups reach gigabytes.
        var files: [UUID: Data] = [:]
        for item in content.attachments {
            let file = folder.appending(path: BackupFolder.attachmentsFolder).appending(path: item.storedName)
            guard let data = try? Data(contentsOf: file), Attachment.sha256(of: data) == item.sha256 else {
                throw RestoreError.damagedAttachment(item.fileName)
            }
            files[item.id] = data
        }
        name = folder.lastPathComponent
        self.content = content
        self.files = files
    }
}

extension Attachment {
    static func sha256(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

private extension BackupContent {
    /// One owner, no id used twice, no link to a missing record, and amounts whose sums fit in Int64.
    var isConsistent: Bool {
        let people = Set(people.map(\.id)), projects = Set(projects.map(\.id))
        let transfers = Set(transfers.map(\.id)), expenses = Set(expenses.map(\.id))
        func known(_ id: UUID?, in ids: Set<UUID>) -> Bool { id.map(ids.contains) ?? true }
        func valid(_ amount: Int64) -> Bool { (0...Validation.maxMinor).contains(amount) }
        return self.people.filter { $0.role == PersonRole.owner.rawValue }.count == 1
            && people.count == self.people.count && projects.count == self.projects.count
            && transfers.count == self.transfers.count && expenses.count == self.expenses.count
            && Set(attachments.map(\.id)).count == attachments.count
            && self.transfers.allSatisfy {
                known($0.sender, in: people) && known($0.recipient, in: people) && known($0.intendedProject, in: projects)
                    && valid($0.amountMinor) && valid($0.receivedXOF) && valid($0.feeMinor ?? 0)
            }
            && self.expenses.allSatisfy {
                known($0.payer, in: people) && known($0.project, in: projects) && valid($0.amountXOF)
            }
            && attachments.allSatisfy { known($0.expense, in: expenses) && known($0.transfer, in: transfers) }
    }
}
