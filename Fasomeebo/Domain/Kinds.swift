// Stored as raw strings: never rename a case without a migration.

/// An enum whose unknown stored values read as `other`.
protocol StoredKind: RawRepresentable, CaseIterable, Hashable where RawValue == String {
    static var other: Self { get }
}

extension StoredKind {
    init(stored raw: String) { self = Self(rawValue: raw) ?? .other }
}

enum PersonRole: String, StoredKind {
    case owner, family, manager, employee, other
}

enum ProjectKind: String, StoredKind {
    case land, construction, plantation, livestock, business, savings, other
}

enum ProjectStatus: String, CaseIterable {
    case planned, active, paused, done
}

enum TransferMethod: String, StoredKind {
    case bankTransfer, mobileMoney, moneyTransferService, cash, other
}

enum ExpenseCategory: String, StoredKind {
    case landPurchase, materials, labour, equipment, plantsAndAnimals
    case paperwork, transport, contribution, other
}
