import Foundation
import Observation

/// The daily backup into the chosen folder, and the export on demand. Both write the same folder.
@MainActor @Observable
final class Backup {
    private(set) var folder: URL?
    private(set) var lastBackup: Date?
    /// Why the last backup failed, until one succeeds.
    private(set) var failure: String?

    private let repository: Repository
    private let defaults: UserDefaults
    private let now: () -> Date

    private static let bookmarkKey = "backupFolder"
    private static let lastBackupKey = "lastBackup"

    init(_ repository: Repository, defaults: UserDefaults = .standard, now: @escaping () -> Date = { .now }) {
        self.repository = repository
        self.defaults = defaults
        self.now = now
        lastBackup = defaults.object(forKey: Self.lastBackupKey) as? Date
        folder = try? resolveFolder()
    }

    /// Checks every minute, so that a day that starts while the app is open is not missed.
    func start() {
        Task {
            while !Task.isCancelled {
                runIfDue()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    /// One backup catches up on all missed days, since each holds everything.
    func runIfDue() {
        guard defaults.data(forKey: Self.bookmarkKey) != nil,
              lastBackup.map({ Day($0) }) != Day(now()) else { return }
        run()
    }

    /// Remembers the folder and writes a first backup at once, which shows that it works.
    func choose(_ url: URL) {
        do {
            defaults.set(try url.bookmarkData(options: .withSecurityScope), forKey: Self.bookmarkKey)
            folder = url
        } catch {
            failure = error.localizedDescription
            return
        }
        run()
    }

    /// Returns the folder written. Access to `url` comes from the open panel.
    func export(to url: URL) throws -> URL {
        // shortcut: written on the main thread, move it off once receipts (T10) make it slow.
        let content = try repository.backupContent()
        return try BackupFolder.write(content, attachments: repository.attachments(), into: url, on: Day(now()))
    }

    private func run() {
        do {
            let url = try resolveFolder()
            guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileWriteNoPermission) }
            defer { url.stopAccessingSecurityScopedResource() }
            _ = try export(to: url)
            folder = url
            lastBackup = now()
            defaults.set(lastBackup, forKey: Self.lastBackupKey)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    private func resolveFolder() throws -> URL {
        guard let bookmark = defaults.data(forKey: Self.bookmarkKey) else { throw CocoaError(.fileNoSuchFile) }
        var isStale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &isStale)
        if isStale, url.startAccessingSecurityScopedResource() {
            defer { url.stopAccessingSecurityScopedResource() }
            // The old bookmark still works today; failing to renew it is not a failed backup.
            if let renewed = try? url.bookmarkData(options: .withSecurityScope) {
                defaults.set(renewed, forKey: Self.bookmarkKey)
            }
        }
        return url
    }
}

enum BackupFolder {
    static let dataFile = "data.json"
    static let attachmentsFolder = "attachments"

    /// Writes Fasomeebo-yyyy-mm-dd, or -2, -3… when it exists: nothing is ever overwritten.
    /// All or nothing: the folder is complete before it gets its name.
    static func write(
        _ content: BackupContent, attachments: [Attachment], into parent: URL, on day: Day
    ) throws -> URL {
        let files = FileManager.default
        let name = "Fasomeebo-\(day.iso)"
        let partial = parent.appending(path: ".\(name)-\(UUID().uuidString).partial", directoryHint: .isDirectory)
        do {
            let receipts = partial.appending(path: attachmentsFolder, directoryHint: .isDirectory)
            // Only the backup's own folders are created: a missing parent, such as an unplugged disk, is an error.
            try files.createDirectory(at: partial, withIntermediateDirectories: false)
            try files.createDirectory(at: receipts, withIntermediateDirectories: false)
            try content.json().write(to: partial.appending(path: dataFile))
            try Data(content.transfersCSV().utf8).write(to: partial.appending(path: "transfers.csv"))
            try Data(content.expensesCSV().utf8).write(to: partial.appending(path: "expenses.csv"))
            for attachment in attachments {
                let item = BackupContent.AttachmentItem(attachment)
                try attachment.data.write(to: receipts.appending(path: item.storedName))
            }
            // A backup that cannot be read back is a failed backup.
            let written = try Data(contentsOf: partial.appending(path: dataFile))
            guard try JSONDecoder().decode(BackupContent.self, from: written) == content else {
                throw CocoaError(.fileReadCorruptFile)
            }
            var target = parent.appending(path: name, directoryHint: .isDirectory)
            var suffix = 2
            while files.fileExists(atPath: target.path) {
                target = parent.appending(path: "\(name)-\(suffix)", directoryHint: .isDirectory)
                suffix += 1
            }
            // Fails if the target has appeared meanwhile.
            try files.moveItem(at: partial, to: target)
            return target
        } catch {
            try? files.removeItem(at: partial)
            throw error
        }
    }
}
