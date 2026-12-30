import Foundation

/// Everything in the database, as written to data.json. Raw values are kept as stored, so that
/// nothing is lost, even a value this version cannot read. Relationships are UUIDs.
/// A change of format needs a new `schemaVersion`: old backups must stay readable.
struct BackupContent: Codable, Equatable {
    static let currentVersion = 1

    var schemaVersion = currentVersion
    var people: [PersonItem]
    var projects: [ProjectItem]
    var transfers: [TransferItem]
    var expenses: [ExpenseItem]
    var attachments: [AttachmentItem]

    struct PersonItem: Codable, Equatable {
        var id: UUID, createdAt: Date, updatedAt: Date
        var name: String, role: String, isArchived: Bool
        var phone: String?, note: String?
    }

    struct ProjectItem: Codable, Equatable {
        var id: UUID, createdAt: Date, updatedAt: Date
        var name: String, kind: String, status: String, startDay: Int
        var isInvestment: Bool, isArchived: Bool
        var location: String?, details: String?
    }

    struct TransferItem: Codable, Equatable {
        var id: UUID, createdAt: Date, updatedAt: Date
        var day: Int, sender: UUID?, recipient: UUID?
        var amountMinor: Int64, currency: String, receivedXOF: Int64, feeMinor: Int64?
        var method: String?, intendedProject: UUID?, note: String?
    }

    struct ExpenseItem: Codable, Equatable {
        var id: UUID, createdAt: Date, updatedAt: Date
        var day: Int, amountXOF: Int64, project: UUID?, payer: UUID?
        var category: String, supplier: String?, note: String?
    }

    struct AttachmentItem: Codable, Equatable {
        var id: UUID, createdAt: Date, updatedAt: Date
        var fileName: String, mimeType: String, sha256: String
        var expense: UUID?, transfer: UUID?

        /// Its file in attachments/, with the extension that lets the Finder open it.
        var storedName: String {
            let ext = (fileName as NSString).pathExtension
            return ext.isEmpty ? id.uuidString : "\(id.uuidString).\(ext)"
        }
    }

    // Dates stay numbers, the default of Codable: read back exactly, fractions of a second included.
    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

// MARK: From the database

extension BackupContent.PersonItem {
    init(_ person: Person) {
        self.init(
            id: person.id, createdAt: person.createdAt, updatedAt: person.updatedAt, name: person.name,
            role: person.roleRaw, isArchived: person.isArchived, phone: person.phone, note: person.note)
    }
}

extension BackupContent.ProjectItem {
    init(_ project: Project) {
        self.init(
            id: project.id, createdAt: project.createdAt, updatedAt: project.updatedAt, name: project.name,
            kind: project.kindRaw, status: project.statusRaw, startDay: project.startDay,
            isInvestment: project.isInvestment, isArchived: project.isArchived, location: project.location,
            details: project.details)
    }
}

extension BackupContent.TransferItem {
    init(_ transfer: Transfer) {
        self.init(
            id: transfer.id, createdAt: transfer.createdAt, updatedAt: transfer.updatedAt, day: transfer.day,
            sender: transfer.sender?.id, recipient: transfer.recipient?.id, amountMinor: transfer.amountMinor,
            currency: transfer.currencyRaw, receivedXOF: transfer.receivedXOF, feeMinor: transfer.feeMinor,
            method: transfer.methodRaw, intendedProject: transfer.intendedProject?.id, note: transfer.note)
    }
}

extension BackupContent.ExpenseItem {
    init(_ expense: Expense) {
        self.init(
            id: expense.id, createdAt: expense.createdAt, updatedAt: expense.updatedAt, day: expense.day,
            amountXOF: expense.amountXOF, project: expense.project?.id, payer: expense.payer?.id,
            category: expense.categoryRaw, supplier: expense.supplier, note: expense.note)
    }
}

extension BackupContent.AttachmentItem {
    init(_ attachment: Attachment) {
        self.init(
            id: attachment.id, createdAt: attachment.createdAt, updatedAt: attachment.updatedAt,
            fileName: attachment.fileName, mimeType: attachment.mimeType, sha256: attachment.sha256,
            expense: attachment.expense?.id, transfer: attachment.transfer?.id)
    }
}

// MARK: Spreadsheets

/// For reading in a spreadsheet; only data.json is restored. Semicolons, decimal commas and the
/// byte order mark are what Excel expects in French and in German.
extension BackupContent {
    func transfersCSV() -> String {
        let people = names(people.map { ($0.id, $0.name) }), projects = names(projects.map { ($0.id, $0.name) })
        return Self.csv(
            ["date", "de", "à", "montant", "devise", "reçu FCFA", "frais", "moyen", "projet prévu", "note"],
            transfers.map { transfer in
                [
                    Self.date(transfer.day), people(transfer.sender), people(transfer.recipient),
                    Self.amount(transfer.amountMinor, transfer.currency), transfer.currency,
                    String(transfer.receivedXOF), transfer.feeMinor.map { Self.amount($0, transfer.currency) } ?? "",
                    transfer.method.map { TransferMethod(stored: $0).label } ?? "", projects(transfer.intendedProject),
                    transfer.note ?? "",
                ]
            })
    }

    func expensesCSV() -> String {
        let people = names(people.map { ($0.id, $0.name) }), projects = names(projects.map { ($0.id, $0.name) })
        return Self.csv(
            ["date", "projet", "catégorie", "montant FCFA", "payé par", "fournisseur", "note"],
            expenses.map { expense in
                [
                    Self.date(expense.day), projects(expense.project), ExpenseCategory(stored: expense.category).label,
                    String(expense.amountXOF), people(expense.payer), expense.supplier ?? "", expense.note ?? "",
                ]
            })
    }

    private func names(_ pairs: [(UUID, String)]) -> (UUID?) -> String {
        let names = Dictionary(pairs, uniquingKeysWith: { first, _ in first })
        return { $0.flatMap { names[$0] } ?? "" }
    }

    private static func date(_ day: Int) -> String { Day(rawValue: day)?.iso ?? String(day) }

    private static func amount(_ minor: Int64, _ currency: String) -> String {
        guard let currency = Currency(rawValue: currency) else { return String(minor) }
        return AmountText.number(minor, currency).filter { !$0.isWhitespace }
    }

    private static func csv(_ header: [String], _ rows: [[String]]) -> String {
        "\u{FEFF}" + ([header] + rows).map { $0.map(field).joined(separator: ";") + "\r\n" }.joined()
    }

    private static func field(_ text: String) -> String {
        // By scalars: Swift sees "\r\n" as one character, equal to neither "\r" nor "\n".
        guard text.unicodeScalars.contains(where: { ";\"\r\n".unicodeScalars.contains($0) }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
