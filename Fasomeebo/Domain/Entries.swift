import Foundation

/// A transfer as the domain sees it, free of SwiftData.
struct TransferEntry: Identifiable, Hashable {
    var id: UUID
    var day: Day
    var senderID: UUID?
    var recipientID: UUID?
    var amount: Money
    /// Paid on top of the amount, in the same currency.
    var feeMinor: Int64 = 0
    /// What actually arrived.
    var receivedXOF: Int64

    /// What left the sender's hands: the amount plus the fee.
    var paidXOF: Int64 {
        Money(minor: amount.minor + feeMinor, currency: amount.currency).inXOF
    }
}

/// An expense as the domain sees it, free of SwiftData.
struct ExpenseEntry: Identifiable, Hashable {
    var id: UUID
    var day: Day
    var amountXOF: Int64
    var projectID: UUID?
    var payerID: UUID?
    var isInvestment: Bool
    var category = ExpenseCategory.other
}
