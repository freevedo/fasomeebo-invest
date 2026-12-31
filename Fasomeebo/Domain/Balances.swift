import Foundation

struct PersonBalance: Equatable {
    var receivedXOF: Int64 = 0
    /// Transfers sent, fees included: a fee is held by nobody.
    var passedOnXOF: Int64 = 0
    var spentXOF: Int64 = 0

    /// Negative when the owner owes this person.
    var heldXOF: Int64 { receivedXOF - passedOnXOF - spentXOF }
}

enum Balances {
    /// Balance of everyone who appears in the entries, except the owner, who has none.
    static func byPerson(
        transfers: [TransferEntry], expenses: [ExpenseEntry], ownerID: UUID
    ) -> [UUID: PersonBalance] {
        var balances = totals(transfers: transfers, expenses: expenses)
        balances[ownerID] = nil
        return balances
    }

    /// The same, owner included: what is held then means nothing for the owner.
    static func totals(transfers: [TransferEntry], expenses: [ExpenseEntry]) -> [UUID: PersonBalance] {
        var balances: [UUID: PersonBalance] = [:]
        for transfer in transfers {
            if let sender = transfer.senderID { balances[sender, default: .init()].passedOnXOF += transfer.paidXOF }
            if let recipient = transfer.recipientID { balances[recipient, default: .init()].receivedXOF += transfer.receivedXOF }
        }
        for expense in expenses {
            if let payer = expense.payerID { balances[payer, default: .init()].spentXOF += expense.amountXOF }
        }
        return balances
    }

    /// Expenses on investment projects. Transfers never count.
    static func invested(_ expenses: [ExpenseEntry]) -> Int64 {
        spent(expenses.filter(\.isInvestment))
    }

    static func spent(_ expenses: [ExpenseEntry]) -> Int64 {
        expenses.reduce(0) { $0 + $1.amountXOF }
    }

    static func fees(_ transfers: [TransferEntry]) -> Int64 {
        transfers.reduce(0) { $0 + Money(minor: $1.feeMinor, currency: $1.amount.currency).inXOF }
    }
}
