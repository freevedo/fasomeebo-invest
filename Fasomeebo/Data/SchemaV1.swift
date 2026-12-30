import Foundation
import SwiftData

typealias Person = SchemaV1.Person
typealias Project = SchemaV1.Project
typealias Transfer = SchemaV1.Transfer
typealias Expense = SchemaV1.Expense
typealias Attachment = SchemaV1.Attachment

/// Frozen once released: a later change goes into a SchemaV2 with a stage in MigrationPlan.
/// CloudKit-compatible on purpose, see docs/adr/0001-cloudkit-compatible-model.md.
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Person.self, Project.self, Transfer.self, Expense.self, Attachment.self]
    }

    @Model final class Person {
        var id = UUID()
        var createdAt = Date.now
        var updatedAt = Date.now
        var name = ""
        var roleRaw = PersonRole.other.rawValue
        var isArchived = false
        var phone: String?
        var note: String?
        @Relationship(deleteRule: .nullify, inverse: \Transfer.sender) var sentTransfers: [Transfer]?
        @Relationship(deleteRule: .nullify, inverse: \Transfer.recipient) var receivedTransfers: [Transfer]?
        @Relationship(deleteRule: .nullify, inverse: \Expense.payer) var expenses: [Expense]?

        var role: PersonRole {
            get { PersonRole(stored: roleRaw) }
            set { roleRaw = newValue.rawValue }
        }

        init(name: String, role: PersonRole) {
            self.name = name
            roleRaw = role.rawValue
        }
    }

    @Model final class Project {
        var id = UUID()
        var createdAt = Date.now
        var updatedAt = Date.now
        var name = ""
        var kindRaw = ProjectKind.other.rawValue
        var statusRaw = ProjectStatus.active.rawValue
        var startDay = 19700101
        /// False for family support: listed, but left out of invested totals.
        var isInvestment = true
        var isArchived = false
        var location: String?
        var details: String?
        @Relationship(deleteRule: .nullify, inverse: \Expense.project) var expenses: [Expense]?
        @Relationship(deleteRule: .nullify, inverse: \Transfer.intendedProject) var intendedTransfers: [Transfer]?

        var kind: ProjectKind {
            get { ProjectKind(stored: kindRaw) }
            set { kindRaw = newValue.rawValue }
        }

        /// The statuses have no `other`; an unknown one reads as active so the project stays visible.
        var status: ProjectStatus {
            get { ProjectStatus(rawValue: statusRaw) ?? .active }
            set { statusRaw = newValue.rawValue }
        }

        init(name: String, kind: ProjectKind, startDay: Day) {
            self.name = name
            kindRaw = kind.rawValue
            self.startDay = startDay.rawValue
        }
    }

    @Model final class Transfer {
        var id = UUID()
        var createdAt = Date.now
        var updatedAt = Date.now
        var day = 19700101
        var sender: Person?
        var recipient: Person?
        var amountMinor: Int64 = 0
        var currencyRaw = Currency.xof.rawValue
        var receivedXOF: Int64 = 0
        var feeMinor: Int64?
        var methodRaw: String?
        var intendedProject: Project?
        var note: String?
        @Relationship(deleteRule: .cascade, inverse: \Attachment.transfer) var attachments: [Attachment]?

        var method: TransferMethod? { methodRaw.map(TransferMethod.init(stored:)) }

        init() {}
    }

    @Model final class Expense {
        var id = UUID()
        var createdAt = Date.now
        var updatedAt = Date.now
        var day = 19700101
        var amountXOF: Int64 = 0
        var project: Project?
        var payer: Person?
        var categoryRaw = ExpenseCategory.other.rawValue
        var supplier: String?
        var note: String?
        @Relationship(deleteRule: .cascade, inverse: \Attachment.expense) var attachments: [Attachment]?

        var category: ExpenseCategory { ExpenseCategory(stored: categoryRaw) }

        init() {}
    }

    @Model final class Attachment {
        var id = UUID()
        var createdAt = Date.now
        var updatedAt = Date.now
        var fileName = ""
        var mimeType = ""
        @Attribute(.externalStorage) var data = Data()
        var sha256 = ""
        var expense: Expense?
        var transfer: Transfer?

        init(fileName: String, mimeType: String, data: Data, sha256: String) {
            self.fileName = fileName
            self.mimeType = mimeType
            self.data = data
            self.sha256 = sha256
        }
    }
}

enum MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
