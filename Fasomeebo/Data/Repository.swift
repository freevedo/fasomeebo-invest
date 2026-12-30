import Foundation
import SwiftData

/// What the user enters for a transfer.
struct TransferFields {
    var day: Day
    var sender: Person?
    var recipient: Person?
    var amount: Money
    var receivedXOF: Int64
    var feeMinor: Int64?
    var method: TransferMethod?
    var intendedProject: Project?
    var note: String?
}

/// What the user enters for an expense.
struct ExpenseFields {
    var day: Day
    var amountXOF: Int64
    var project: Project?
    var payer: Person?
    var category: ExpenseCategory
    var supplier: String?
    var note: String?
}

struct ValidationError: Error, Equatable {
    var issues: Set<ValidationIssue>
}

enum RepositoryError: Error {
    /// A person or project with entries can only be archived.
    case hasEntries
    /// There is exactly one owner: never added, archived, deleted or given another role.
    case ownerIsFixed
}

/// The only place that writes to the database. Input is checked before any model is touched,
/// and every write is saved at once or rolled back.
@MainActor
struct Repository {
    /// Kept because a context does not retain its container, and traps once it is gone.
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init(_ container: ModelContainer) {
        self.container = container
        context.autosaveEnabled = false
    }

    // MARK: People

    /// The owner, created on first launch.
    @discardableResult
    func seedOwner() throws -> Person {
        let role = PersonRole.owner.rawValue
        if let owner = try context.fetch(FetchDescriptor<Person>(predicate: #Predicate { $0.roleRaw == role })).first {
            return owner
        }
        let owner = Person(name: String(localized: "Moi"), role: .owner)
        try write { context.insert(owner) }
        return owner
    }

    @discardableResult
    func addPerson(name: String, role: PersonRole, phone: String? = nil, note: String? = nil) throws -> Person {
        guard role != .owner else { throw RepositoryError.ownerIsFixed }
        let person = Person(name: try checked(name), role: role)
        person.phone = filled(phone)
        person.note = filled(note)
        try write { context.insert(person) }
        return person
    }

    func update(_ person: Person, name: String, role: PersonRole, phone: String?, note: String?) throws {
        guard (person.role == .owner) == (role == .owner) else { throw RepositoryError.ownerIsFixed }
        let name = try checked(name)
        try write {
            person.name = name
            person.role = role
            person.phone = filled(phone)
            person.note = filled(note)
            person.updatedAt = .now
        }
    }

    func setArchived(_ isArchived: Bool, _ person: Person) throws {
        guard person.role != .owner else { throw RepositoryError.ownerIsFixed }
        try write {
            person.isArchived = isArchived
            person.updatedAt = .now
        }
    }

    func delete(_ person: Person) throws {
        guard person.role != .owner else { throw RepositoryError.ownerIsFixed }
        guard !person.hasEntries else { throw RepositoryError.hasEntries }
        try write { context.delete(person) }
    }

    // MARK: Projects

    @discardableResult
    func addProject(
        name: String, kind: ProjectKind, status: ProjectStatus = .active, startDay: Day,
        isInvestment: Bool = true, location: String? = nil, details: String? = nil
    ) throws -> Project {
        let project = Project(name: try checked(name), kind: kind, startDay: startDay)
        project.status = status
        project.isInvestment = isInvestment
        project.location = filled(location)
        project.details = filled(details)
        try write { context.insert(project) }
        return project
    }

    func update(
        _ project: Project, name: String, kind: ProjectKind, status: ProjectStatus, startDay: Day,
        isInvestment: Bool, location: String?, details: String?
    ) throws {
        let name = try checked(name)
        try write {
            project.name = name
            project.kind = kind
            project.status = status
            project.startDay = startDay.rawValue
            project.isInvestment = isInvestment
            project.location = filled(location)
            project.details = filled(details)
            project.updatedAt = .now
        }
    }

    func setArchived(_ isArchived: Bool, _ project: Project) throws {
        try write {
            project.isArchived = isArchived
            project.updatedAt = .now
        }
    }

    func delete(_ project: Project) throws {
        guard !project.hasEntries else { throw RepositoryError.hasEntries }
        try write { context.delete(project) }
    }

    // MARK: Transfers and expenses

    /// Adds a transfer, or updates `transfer` when given.
    @discardableResult
    func save(_ fields: TransferFields, to transfer: Transfer? = nil, today: Day = Day(.now)) throws -> Transfer {
        try check(Validation.issues(in: TransferEntry(fields, id: transfer?.id ?? UUID()), today: today))
        let target = transfer ?? Transfer()
        try write {
            if transfer == nil { context.insert(target) }
            target.day = fields.day.rawValue
            target.sender = fields.sender
            target.recipient = fields.recipient
            target.amountMinor = fields.amount.minor
            target.currencyRaw = fields.amount.currency.rawValue
            target.receivedXOF = fields.receivedXOF
            target.feeMinor = fields.feeMinor
            target.methodRaw = fields.method?.rawValue
            target.intendedProject = fields.intendedProject
            target.note = filled(fields.note)
            target.updatedAt = .now
        }
        return target
    }

    /// Adds an expense, or updates `expense` when given.
    @discardableResult
    func save(_ fields: ExpenseFields, to expense: Expense? = nil, today: Day = Day(.now)) throws -> Expense {
        try check(Validation.issues(in: ExpenseEntry(fields, id: expense?.id ?? UUID()), today: today))
        let target = expense ?? Expense()
        try write {
            if expense == nil { context.insert(target) }
            target.day = fields.day.rawValue
            target.amountXOF = fields.amountXOF
            target.project = fields.project
            target.payer = fields.payer
            target.categoryRaw = fields.category.rawValue
            target.supplier = filled(fields.supplier)
            target.note = filled(fields.note)
            target.updatedAt = .now
        }
        return target
    }

    /// Attachments go with it.
    func delete(_ transfer: Transfer) throws { try write { context.delete(transfer) } }

    /// Attachments go with it.
    func delete(_ expense: Expense) throws { try write { context.delete(expense) } }

    /// All of them, or none.
    func add(_ files: [ReceiptFile], to transfer: Transfer) throws {
        try add(files, isStored: transfer.modelContext != nil) { $0.transfer = transfer }
    }

    /// All of them, or none.
    func add(_ files: [ReceiptFile], to expense: Expense) throws {
        try add(files, isStored: expense.modelContext != nil) { $0.expense = expense }
    }

    private func add(_ files: [ReceiptFile], isStored: Bool, link: (Attachment) -> Void) throws {
        // The entry may have been deleted while the files were being read.
        guard isStored else { return }
        try write {
            for file in files {
                let attachment = Attachment(
                    fileName: file.name, mimeType: file.mimeType, data: file.data,
                    sha256: Attachment.sha256(of: file.data))
                context.insert(attachment)
                link(attachment)
            }
        }
    }

    func delete(_ attachment: Attachment) throws {
        try write {
            // Unlinked first, so that no view reads it once deleted.
            attachment.expense = nil
            attachment.transfer = nil
            context.delete(attachment)
        }
    }

    /// The transfer entered last, whose people and currency a new one repeats.
    func lastTransfer() throws -> Transfer? {
        var latest = FetchDescriptor<Transfer>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        latest.fetchLimit = 1
        return try context.fetch(latest).first
    }

    /// The expense entered last, whose project and payer a new one repeats.
    func lastExpense() throws -> Expense? {
        var latest = FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        latest.fetchLimit = 1
        return try context.fetch(latest).first
    }

    /// Whether to ask before saving. An edit that leaves day, amount and person alone is never questioned.
    func isLikelyDuplicate(_ fields: TransferFields, editing transfer: Transfer? = nil) throws -> Bool {
        let entry = TransferEntry(fields, id: transfer?.id ?? UUID())
        if let stored = transfer.flatMap({ try? TransferEntry($0) }), stored.day == entry.day,
           stored.amount == entry.amount, stored.recipientID == entry.recipientID { return false }
        let day = fields.day.rawValue
        let sameDay = try context.fetch(FetchDescriptor<Transfer>(predicate: #Predicate { $0.day == day }))
        // An unreadable entry cannot be compared, and must not block new ones.
        return Validation.isLikelyDuplicate(entry, among: sameDay.compactMap { try? TransferEntry($0) })
    }

    /// Whether to ask before saving. An edit that leaves day, amount and person alone is never questioned.
    func isLikelyDuplicate(_ fields: ExpenseFields, editing expense: Expense? = nil) throws -> Bool {
        let entry = ExpenseEntry(fields, id: expense?.id ?? UUID())
        if let stored = expense.flatMap({ try? ExpenseEntry($0) }), stored.day == entry.day,
           stored.amountXOF == entry.amountXOF, stored.payerID == entry.payerID { return false }
        let day = fields.day.rawValue
        let sameDay = try context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.day == day }))
        return Validation.isLikelyDuplicate(entry, among: sameDay.compactMap { try? ExpenseEntry($0) })
    }

    // MARK: Domain view of the data

    func transferEntries() throws -> [TransferEntry] {
        try context.fetch(FetchDescriptor<Transfer>()).map(TransferEntry.init)
    }

    func expenseEntries() throws -> [ExpenseEntry] {
        try context.fetch(FetchDescriptor<Expense>()).map(ExpenseEntry.init)
    }

    // MARK: Backup

    func backupContent() throws -> BackupContent {
        BackupContent(
            people: try context.fetch(FetchDescriptor<Person>(sortBy: [SortDescriptor(\.createdAt)])).map { .init($0) },
            projects: try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.createdAt)])).map { .init($0) },
            transfers: try context.fetch(
                FetchDescriptor<Transfer>(sortBy: [SortDescriptor(\.day), SortDescriptor(\.createdAt)])).map { .init($0) },
            expenses: try context.fetch(
                FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.day), SortDescriptor(\.createdAt)])).map { .init($0) },
            attachments: try attachments().map { .init($0) })
    }

    func attachments() throws -> [Attachment] {
        try context.fetch(FetchDescriptor<Attachment>(sortBy: [SortDescriptor(\.createdAt)]))
    }

    // MARK: Restore

    /// True while there is nothing but the owner created on first launch.
    func isEmpty() throws -> Bool {
        let owner = PersonRole.owner.rawValue
        return try context.fetchCount(FetchDescriptor<Person>(predicate: #Predicate { $0.roleRaw != owner })) == 0
            && context.fetchCount(FetchDescriptor<Project>()) == 0
            && context.fetchCount(FetchDescriptor<Transfer>()) == 0
            && context.fetchCount(FetchDescriptor<Expense>()) == 0
            && context.fetchCount(FetchDescriptor<Attachment>()) == 0
    }

    /// Everything as it was saved, ids and dates included, or nothing at all.
    func restore(_ backup: CheckedBackup) throws {
        guard try isEmpty() else { throw RestoreError.notEmpty }
        // The owner is filled in rather than replaced: a view may be showing it.
        let owner = try seedOwner()
        let content = backup.content
        try write {
            var people: [UUID: Person] = [:], projects: [UUID: Project] = [:]
            var transfers: [UUID: Transfer] = [:], expenses: [UUID: Expense] = [:]
            for item in content.people {
                let isOwner = item.role == PersonRole.owner.rawValue
                let person = isOwner ? owner : Person(name: item.name, role: .other)
                if !isOwner { context.insert(person) }
                person.id = item.id
                person.createdAt = item.createdAt
                person.updatedAt = item.updatedAt
                person.name = item.name
                person.roleRaw = item.role
                person.isArchived = item.isArchived
                person.phone = item.phone
                person.note = item.note
                people[item.id] = person
            }
            for item in content.projects {
                let project = Project(name: item.name, kind: .other, startDay: Day(.now))
                context.insert(project)
                project.id = item.id
                project.createdAt = item.createdAt
                project.updatedAt = item.updatedAt
                project.kindRaw = item.kind
                project.statusRaw = item.status
                project.startDay = item.startDay
                project.isInvestment = item.isInvestment
                project.isArchived = item.isArchived
                project.location = item.location
                project.details = item.details
                projects[item.id] = project
            }
            for item in content.transfers {
                let transfer = Transfer()
                context.insert(transfer)
                transfer.id = item.id
                transfer.createdAt = item.createdAt
                transfer.updatedAt = item.updatedAt
                transfer.day = item.day
                transfer.sender = item.sender.flatMap { people[$0] }
                transfer.recipient = item.recipient.flatMap { people[$0] }
                transfer.amountMinor = item.amountMinor
                transfer.currencyRaw = item.currency
                transfer.receivedXOF = item.receivedXOF
                transfer.feeMinor = item.feeMinor
                transfer.methodRaw = item.method
                transfer.intendedProject = item.intendedProject.flatMap { projects[$0] }
                transfer.note = item.note
                transfers[item.id] = transfer
            }
            for item in content.expenses {
                let expense = Expense()
                context.insert(expense)
                expense.id = item.id
                expense.createdAt = item.createdAt
                expense.updatedAt = item.updatedAt
                expense.day = item.day
                expense.amountXOF = item.amountXOF
                expense.project = item.project.flatMap { projects[$0] }
                expense.payer = item.payer.flatMap { people[$0] }
                expense.categoryRaw = item.category
                expense.supplier = item.supplier
                expense.note = item.note
                expenses[item.id] = expense
            }
            for item in content.attachments {
                let attachment = Attachment(
                    fileName: item.fileName, mimeType: item.mimeType, data: backup.files[item.id] ?? Data(),
                    sha256: item.sha256)
                context.insert(attachment)
                attachment.id = item.id
                attachment.createdAt = item.createdAt
                attachment.updatedAt = item.updatedAt
                attachment.expense = item.expense.flatMap { expenses[$0] }
                attachment.transfer = item.transfer.flatMap { transfers[$0] }
            }
        }
    }

    // MARK: Helpers

    private func write(_ change: () -> Void) throws {
        change()
        do { try context.save() } catch {
            context.rollback()
            throw error
        }
    }

    private func check(_ issues: Set<ValidationIssue>) throws {
        if !issues.isEmpty { throw ValidationError(issues: issues) }
    }

    private func checked(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try check(trimmed.isEmpty ? [.missingName] : [])
        return trimmed
    }

    /// An optional text left blank is stored as nil.
    private func filled(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension Person {
    var hasEntries: Bool {
        !(sentTransfers ?? []).isEmpty || !(receivedTransfers ?? []).isEmpty || !(expenses ?? []).isEmpty
    }
}

extension Project {
    var hasEntries: Bool { !(expenses ?? []).isEmpty || !(intendedTransfers ?? []).isEmpty }
}

/// A stored day or currency the app cannot read: reported, never guessed, because a guess
/// would silently change the totals.
struct UnreadableEntry: Error { var id: UUID }

extension TransferEntry {
    init(_ fields: TransferFields, id: UUID) {
        self.init(
            id: id, day: fields.day, senderID: fields.sender?.id, recipientID: fields.recipient?.id,
            amount: fields.amount, feeMinor: fields.feeMinor ?? 0, receivedXOF: fields.receivedXOF)
    }

    init(_ transfer: Transfer) throws {
        guard let day = Day(rawValue: transfer.day), let currency = Currency(rawValue: transfer.currencyRaw) else {
            throw UnreadableEntry(id: transfer.id)
        }
        self.init(
            id: transfer.id, day: day, senderID: transfer.sender?.id, recipientID: transfer.recipient?.id,
            amount: Money(minor: transfer.amountMinor, currency: currency),
            feeMinor: transfer.feeMinor ?? 0, receivedXOF: transfer.receivedXOF)
    }
}

extension ExpenseEntry {
    init(_ fields: ExpenseFields, id: UUID) {
        self.init(
            id: id, day: fields.day, amountXOF: fields.amountXOF, projectID: fields.project?.id,
            payerID: fields.payer?.id, isInvestment: fields.project?.isInvestment ?? false, category: fields.category)
    }

    init(_ expense: Expense) throws {
        guard let day = Day(rawValue: expense.day) else { throw UnreadableEntry(id: expense.id) }
        self.init(
            id: expense.id, day: day, amountXOF: expense.amountXOF, projectID: expense.project?.id,
            payerID: expense.payer?.id, isInvestment: expense.project?.isInvestment ?? false,
            category: expense.category)
    }
}

/// Totals over stored entries. Nil when an entry cannot be read: no figure is better than a wrong one.
extension Balances {
    static func byPerson(
        _ transfers: [Transfer], _ expenses: [Expense], people: [Person]
    ) -> [UUID: PersonBalance]? {
        guard let owner = people.first(where: { $0.role == .owner }),
              let transfers = try? transfers.map(TransferEntry.init),
              let expenses = try? expenses.map(ExpenseEntry.init) else { return nil }
        return byPerson(transfers: transfers, expenses: expenses, ownerID: owner.id)
    }
}

extension ProjectHistory {
    /// `expenses` may include those of other projects.
    init?(_ project: Project, _ expenses: [Expense]) {
        guard let entries = try? expenses.filter({ $0.project == project }).map(ExpenseEntry.init) else { return nil }
        self.init(entries)
    }
}
