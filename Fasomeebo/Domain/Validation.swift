import Foundation

enum ValidationIssue: Error, Hashable {
    case amountNotPositive, receivedNotPositive, feeNegative, amountTooLarge
    case missingSender, missingRecipient, senderIsRecipient
    case missingProject, missingPayer
    case dayInFuture
    case missingName
}

enum Validation {
    /// Far above any real entry, and low enough that sums and conversions fit in Int64.
    static let maxMinor: Int64 = 1_000_000_000_000

    static func issues(in transfer: TransferEntry, today: Day) -> Set<ValidationIssue> {
        var issues: Set<ValidationIssue> = []
        if transfer.amount.minor <= 0 { issues.insert(.amountNotPositive) }
        if transfer.receivedXOF <= 0 { issues.insert(.receivedNotPositive) }
        if transfer.feeMinor < 0 { issues.insert(.feeNegative) }
        if max(transfer.amount.minor, transfer.receivedXOF, transfer.feeMinor) > maxMinor { issues.insert(.amountTooLarge) }
        if transfer.senderID == nil { issues.insert(.missingSender) }
        if transfer.recipientID == nil { issues.insert(.missingRecipient) }
        if let sender = transfer.senderID, sender == transfer.recipientID { issues.insert(.senderIsRecipient) }
        if transfer.day > today { issues.insert(.dayInFuture) }
        return issues
    }

    static func issues(in expense: ExpenseEntry, today: Day) -> Set<ValidationIssue> {
        var issues: Set<ValidationIssue> = []
        if expense.amountXOF <= 0 { issues.insert(.amountNotPositive) }
        if expense.amountXOF > maxMinor { issues.insert(.amountTooLarge) }
        if expense.projectID == nil { issues.insert(.missingProject) }
        if expense.payerID == nil { issues.insert(.missingPayer) }
        if expense.day > today { issues.insert(.dayInFuture) }
        return issues
    }

    /// Same day, amount and recipient as another transfer: ask before saving.
    static func isLikelyDuplicate(_ transfer: TransferEntry, among others: [TransferEntry]) -> Bool {
        others.contains {
            $0.id != transfer.id && $0.day == transfer.day && $0.amount == transfer.amount
                && $0.recipientID == transfer.recipientID
        }
    }

    /// Same day, amount and payer as another expense: ask before saving.
    static func isLikelyDuplicate(_ expense: ExpenseEntry, among others: [ExpenseEntry]) -> Bool {
        others.contains {
            $0.id != expense.id && $0.day == expense.day && $0.amountXOF == expense.amountXOF
                && $0.payerID == expense.payerID
        }
    }
}
