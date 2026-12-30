import Foundation

enum EntryField: Hashable, CaseIterable {
    // In the order of the sheets: the first wrong typed field gets the cursor.
    case amount, received, project, sender, recipient, payer, day, fee

    static let typed: [EntryField] = [.amount, .received, .fee]
}

/// What is typed in the transfer sheet, before it is valid.
struct TransferForm {
    var amountText = ""
    private(set) var currency = Currency.eur
    /// Nil while the received amount follows the amount sent.
    private(set) var receivedText: String?
    var sender: Person?
    var recipient: Person?
    var date = Date.now
    var feeText = ""
    var method: TransferMethod?
    var project: Project?
    var note = ""

    /// A new transfer, with the people and currency of the last one. The intended project is not
    /// repeated: it is optional, so a wrong one would go unnoticed.
    init(last: Transfer?, owner: Person?) {
        sender = last == nil ? owner : last?.sender.flatMap { $0.isArchived ? nil : $0 }
        recipient = last?.recipient.flatMap { $0.isArchived ? nil : $0 }
        currency = last.flatMap { Currency(rawValue: $0.currencyRaw) } ?? .eur
    }

    init(editing transfer: Transfer) {
        // An unreadable currency leaves the amount to be typed again, never guessed.
        if let stored = Currency(rawValue: transfer.currencyRaw) {
            currency = stored
            amountText = AmountText.number(transfer.amountMinor, stored)
            feeText = transfer.feeMinor.map { AmountText.number($0, stored) } ?? ""
        }
        sender = transfer.sender
        recipient = transfer.recipient
        date = Day(rawValue: transfer.day)?.date ?? .now
        method = transfer.method
        project = transfer.intendedProject
        note = transfer.note ?? ""
        if transfer.receivedXOF != calculatedXOF { receivedText = AmountText.number(transfer.receivedXOF, .xof) }
    }

    private var amountMinor: Int64? { AmountText.minor(amountText, currency) }

    var calculatedXOF: Int64 { Money(minor: amountMinor ?? 0, currency: currency).inXOF }

    var isReceivedOverwritten: Bool { receivedText != nil }

    var received: String {
        get { receivedText ?? (calculatedXOF == 0 ? "" : AmountText.number(calculatedXOF, .xof)) }
        // A text field also writes back what it already shows: that is not an overwrite.
        set { if newValue != received { receivedText = newValue } }
    }

    mutating func resetReceived() { receivedText = nil }

    mutating func setCurrency(_ new: Currency) {
        amountText = AmountText.rewritten(amountText, from: currency, to: new)
        feeText = AmountText.rewritten(feeText, from: currency, to: new)
        currency = new
    }

    /// Tidies a figure once the cursor leaves it.
    mutating func tidy(_ field: EntryField) {
        switch field {
        case .amount: amountText = tidied(amountText, currency)
        case .fee: feeText = tidied(feeText, currency)
        case .received:
            guard let text = receivedText else { return }
            receivedText = AmountText.minor(text, .xof) == calculatedXOF ? nil : tidied(text, .xof)
        default: break
        }
    }

    var fields: TransferFields {
        TransferFields(
            day: Day(date), sender: sender, recipient: recipient,
            amount: Money(minor: amountMinor ?? 0, currency: currency),
            receivedXOF: receivedText.map { AmountText.minor($0, .xof) ?? 0 } ?? calculatedXOF,
            feeMinor: AmountText.minor(feeText, currency), method: method, intendedProject: project, note: note)
    }

    /// Empty when the transfer can be saved.
    func errors(today: Day = Day(.now)) -> [EntryField: String] {
        let fields = fields
        let issues = Validation.issues(in: TransferEntry(fields, id: UUID()), today: today)
        var errors: [EntryField: String] = [:]
        errors[.amount] = amountError(amountText, currency, notPositive: issues.contains(.amountNotPositive))
        if let receivedText {
            errors[.received] = isUnreadable(receivedText, .xof) ? unreadable(.xof)
                : issues.contains(.receivedNotPositive) ? String(localized: "Le montant reçu doit être supérieur à zéro.")
                : fields.receivedXOF > Validation.maxMinor ? tooLarge : nil
        } else if errors[.amount] == nil, fields.receivedXOF > Validation.maxMinor {
            // Still calculated, so the amount is what must change.
            errors[.amount] = tooLarge
        }
        errors[.fee] = isUnreadable(feeText, currency) ? unreadable(currency)
            : issues.contains(.feeNegative) ? String(localized: "Les frais ne peuvent pas être négatifs.")
            : fields.feeMinor ?? 0 > Validation.maxMinor ? tooLarge : nil
        if issues.contains(.missingSender) { errors[.sender] = String(localized: "Choisissez un expéditeur.") }
        if issues.contains(.missingRecipient) { errors[.recipient] = String(localized: "Choisissez un destinataire.") }
        if issues.contains(.senderIsRecipient) {
            errors[.recipient] = String(localized: "L’expéditeur et le destinataire doivent être différents.")
        }
        if issues.contains(.dayInFuture) { errors[.day] = dayInFuture }
        return errors
    }
}

/// What is typed in the expense sheet, before it is valid.
struct ExpenseForm {
    var amountText = ""
    var project: Project?
    var category = ExpenseCategory.other
    var payer: Person?
    var date = Date.now
    var supplier = ""
    var note = ""

    /// A new expense, with the project and payer of the last one.
    init(last: Expense?, owner: Person?) {
        project = last?.project.flatMap { $0.isArchived ? nil : $0 }
        payer = last == nil ? owner : last?.payer.flatMap { $0.isArchived ? nil : $0 }
    }

    init(editing expense: Expense) {
        amountText = AmountText.number(expense.amountXOF, .xof)
        project = expense.project
        category = expense.category
        payer = expense.payer
        date = Day(rawValue: expense.day)?.date ?? .now
        supplier = expense.supplier ?? ""
        note = expense.note ?? ""
    }

    mutating func tidyAmount() { amountText = tidied(amountText, .xof) }

    var fields: ExpenseFields {
        ExpenseFields(
            day: Day(date), amountXOF: AmountText.minor(amountText, .xof) ?? 0, project: project, payer: payer,
            category: category, supplier: supplier, note: note)
    }

    /// Empty when the expense can be saved.
    func errors(today: Day = Day(.now)) -> [EntryField: String] {
        let issues = Validation.issues(in: ExpenseEntry(fields, id: UUID()), today: today)
        var errors: [EntryField: String] = [:]
        errors[.amount] = amountError(amountText, .xof, notPositive: issues.contains(.amountNotPositive))
        if issues.contains(.missingProject) { errors[.project] = String(localized: "Choisissez un projet.") }
        if issues.contains(.missingPayer) { errors[.payer] = String(localized: "Choisissez la personne qui a payé.") }
        if issues.contains(.dayInFuture) { errors[.day] = dayInFuture }
        return errors
    }
}

private func isUnreadable(_ text: String, _ currency: Currency) -> Bool {
    text.contains { !$0.isWhitespace } && AmountText.minor(text, currency) == nil
}

private func tidied(_ text: String, _ currency: Currency) -> String {
    AmountText.minor(text, currency).map { AmountText.number($0, currency) } ?? text
}

private func amountError(_ text: String, _ currency: Currency, notPositive: Bool) -> String? {
    if isUnreadable(text, currency) { return unreadable(currency) }
    if notPositive { return String(localized: "Saisissez un montant supérieur à zéro.") }
    return AmountText.minor(text, currency) ?? 0 > Validation.maxMinor ? tooLarge : nil
}

private func unreadable(_ currency: Currency) -> String {
    currency == .eur
        ? String(localized: "Montant illisible. Exemple\u{00A0}: 1\u{00A0}500,50")
        : String(localized: "Montant illisible. Exemple\u{00A0}: 350\u{00A0}000")
}

private var tooLarge: String { String(localized: "Ce montant est trop élevé. Vérifiez les zéros.") }
private var dayInFuture: String { String(localized: "La date ne peut pas être dans le futur.") }
