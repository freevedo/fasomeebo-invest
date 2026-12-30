import SwiftData
import SwiftUI

struct TransferSheet: View {
    let state: AppState
    let transfer: Transfer?
    @State private var form: TransferForm
    @State private var status = EntrySheetStatus()
    @FocusState private var focus: EntryField?
    @Query private var people: [Person]
    @Query private var projects: [Project]
    @Environment(\.dismiss) private var dismiss

    init(state: AppState, transfer: Transfer?) {
        self.state = state
        self.transfer = transfer
        _form = State(initialValue: transfer.map(TransferForm.init(editing:))
            ?? TransferForm(last: try? state.repository.lastTransfer(), owner: try? state.repository.seedOwner()))
    }

    var body: some View {
        let errors = status.isRefused ? form.errors() : [:]
        SheetFrame(
            title: transfer == nil ? "Nouveau transfert" : "Modifier le transfert", isNew: transfer == nil,
            failure: status.failure, confirm: { confirm() }
        ) {
            Section {
                FieldRow(error: errors[.amount]) {
                    LabeledContent("Montant") {
                        HStack {
                            TextField("Montant", text: $form.amountText, prompt: Text("Obligatoire"))
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                                .focused($focus, equals: .amount)
                            Picker("Devise", selection: Binding { form.currency } set: { form.setCurrency($0) }) {
                                ForEach(Currency.allCases, id: \.self) { Text($0.symbol) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                }
                FieldRow(error: errors[.received]) {
                    TextField("Reçu (FCFA)", text: $form.received, prompt: Text("Obligatoire"))
                        .focused($focus, equals: .received)
                    receivedHint
                }
                FieldRow(error: errors[.sender]) {
                    RecordPicker(title: "De", selection: $form.sender, options: options(keeping: transfer?.sender))
                }
                FieldRow(error: errors[.recipient]) {
                    let recipients = options(keeping: transfer?.recipient)
                    if recipients.allSatisfy({ $0.role == .owner }) {
                        LabeledContent {
                            Button("Nouvelle personne…") { status.creating = .newPerson }
                        } label: {
                            Text("À \(Text("(aucune autre personne)").foregroundStyle(.secondary))")
                        }
                    } else {
                        RecordPicker(title: "À", selection: $form.recipient, options: recipients)
                    }
                }
                FieldRow(error: errors[.day]) {
                    DatePicker("Date", selection: $form.date, displayedComponents: .date)
                }
            }
            Section {
                FieldRow(error: errors[.fee]) {
                    TextField("Frais (\(form.currency.symbol))", text: $form.feeText, prompt: Text("Facultatif"))
                        .focused($focus, equals: .fee)
                }
                Picker("Moyen", selection: $form.method) {
                    Text("Non précisé").tag(TransferMethod?.none)
                    ForEach(TransferMethod.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
                }
                RecordPicker(
                    title: "Projet prévu", none: "Aucun", selection: $form.project,
                    options: ProjectSections(projects).choices(keeping: transfer?.intendedProject))
                TextField("Note", text: $form.note, prompt: Text("Facultatif"), axis: .vertical)
            } footer: {
                Text("Les frais sont payés en plus du montant.").foregroundStyle(.secondary)
            }
        }
        .onAppear { focus = .amount }
        .onChange(of: focus) { left, _ in if let left { form.tidy(left) } }
        .creationSheet(state, $status.creating) { record in
            if case .person(let person) = record { form.recipient = person }
        }
        .alert("Enregistrer ce transfert en double\u{00A0}?", isPresented: $status.asksAboutDuplicate) {
            DuplicateButtons { confirm(acceptingDuplicate: true) }
        } message: {
            let fields = form.fields
            Text("Un transfert de \(AmountText.full(fields.amount)) à \(fields.recipient?.name ?? "") existe déjà à la date du \(fields.day.date.formatted(date: .long, time: .omitted)).")
        }
    }

    @ViewBuilder private var receivedHint: some View {
        HStack {
            if form.isReceivedOverwritten {
                Label(
                    "Modifié · calculé\u{00A0}: \(AmountText.full(Money(minor: form.calculatedXOF, currency: .xof)))",
                    systemImage: "pencil")
                Spacer()
                Button("Rétablir", systemImage: "arrow.uturn.backward") { form.resetReceived() }
                    .controlSize(.small)
            } else {
                Text(form.currency == .eur ? "Calculé\u{00A0}: 1\u{00A0}€ = 655,957\u{00A0}FCFA" : "Identique au montant envoyé")
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    private func options(keeping person: Person?) -> [Person] { PeopleSections(people).choices(keeping: person) }

    private func confirm(acceptingDuplicate: Bool = false) {
        guard status.accepts(form.errors(), focus: { focus = $0 }) else { return }
        status.attempt {
            if !acceptingDuplicate, try state.repository.isLikelyDuplicate(form.fields, editing: transfer) {
                status.asksAboutDuplicate = true
                return
            }
            let saved = try state.repository.save(form.fields, to: transfer)
            if transfer == nil { state.select(.transfer(saved)) }
            dismiss()
        }
    }
}

struct ExpenseSheet: View {
    let state: AppState
    let expense: Expense?
    @State private var form: ExpenseForm
    @State private var status = EntrySheetStatus()
    @FocusState private var focus: EntryField?
    @Query private var people: [Person]
    @Query private var projects: [Project]
    @Environment(\.dismiss) private var dismiss

    init(state: AppState, expense: Expense?) {
        self.state = state
        self.expense = expense
        _form = State(initialValue: expense.map(ExpenseForm.init(editing:))
            ?? ExpenseForm(last: try? state.repository.lastExpense(), owner: try? state.repository.seedOwner()))
    }

    var body: some View {
        let errors = status.isRefused ? form.errors() : [:]
        SheetFrame(
            title: expense == nil ? "Nouvelle dépense" : "Modifier la dépense", isNew: expense == nil,
            failure: status.failure, confirm: { confirm() }
        ) {
            Section {
                FieldRow(error: errors[.amount]) {
                    TextField("Montant (FCFA)", text: $form.amountText, prompt: Text("Obligatoire"))
                        .focused($focus, equals: .amount)
                }
                FieldRow(error: errors[.project]) {
                    let choices = ProjectSections(projects).choices(keeping: expense?.project)
                    if choices.isEmpty {
                        LabeledContent {
                            Button("Nouveau projet…") { status.creating = .newProject }
                        } label: {
                            Text("Projet \(Text("(aucun)").foregroundStyle(.secondary))")
                        }
                    } else {
                        RecordPicker(title: "Projet", selection: $form.project, options: choices)
                    }
                }
                Picker("Catégorie", selection: $form.category) {
                    ForEach(ExpenseCategory.allCases, id: \.self) { Text($0.label) }
                }
                FieldRow(error: errors[.payer]) {
                    RecordPicker(
                        title: "Payé par", selection: $form.payer,
                        options: PeopleSections(people).choices(keeping: expense?.payer))
                }
                FieldRow(error: errors[.day]) {
                    DatePicker("Date", selection: $form.date, displayedComponents: .date)
                }
            }
            Section {
                TextField("Fournisseur", text: $form.supplier, prompt: Text("Facultatif"))
                TextField("Note", text: $form.note, prompt: Text("Facultatif"), axis: .vertical)
            }
        }
        .onAppear { focus = .amount }
        .onChange(of: focus) { left, _ in if left == .amount { form.tidyAmount() } }
        .creationSheet(state, $status.creating) { record in
            if case .project(let project) = record { form.project = project }
        }
        .alert("Enregistrer cette dépense en double\u{00A0}?", isPresented: $status.asksAboutDuplicate) {
            DuplicateButtons { confirm(acceptingDuplicate: true) }
        } message: {
            let fields = form.fields
            Text("Une dépense de \(AmountText.full(Money(minor: fields.amountXOF, currency: .xof))) payée par \(fields.payer?.name ?? "") existe déjà à la date du \(fields.day.date.formatted(date: .long, time: .omitted)).")
        }
    }

    private func confirm(acceptingDuplicate: Bool = false) {
        guard status.accepts(form.errors(), focus: { focus = $0 }) else { return }
        status.attempt {
            if !acceptingDuplicate, try state.repository.isLikelyDuplicate(form.fields, editing: expense) {
                status.asksAboutDuplicate = true
                return
            }
            let saved = try state.repository.save(form.fields, to: expense)
            if expense == nil { state.select(.expense(saved)) }
            dismiss()
        }
    }
}

/// What both entry sheets track besides the form.
@Observable
private final class EntrySheetStatus {
    /// Errors are shown from the first refused attempt on, and leave as fields are corrected.
    private(set) var isRefused = false
    private(set) var failure: String?
    var asksAboutDuplicate = false
    /// The project or person sheet opened on top.
    var creating: Sheet?

    func accepts(_ errors: [EntryField: String], focus: (EntryField) -> Void) -> Bool {
        if errors.isEmpty { return true }
        isRefused = true
        if let field = EntryField.typed.first(where: { errors[$0] != nil }) { focus(field) }
        let messages = EntryField.allCases.compactMap { errors[$0] }.joined(separator: " ")
        AccessibilityNotification.Announcement(messages).post()
        return false
    }

    func attempt(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }
}

private struct DuplicateButtons: View {
    let save: () -> Void

    var body: some View {
        Button("Enregistrer quand même", action: save)
        // The default, so that a second Return does not save the duplicate.
        Button("Annuler", role: .cancel) {}.keyboardShortcut(.defaultAction)
    }
}

/// A menu of people or projects. Without a `none` label, nothing chosen reads "Choisir…".
private struct RecordPicker<Model: PersistentModel & Choosable>: View {
    let title: LocalizedStringKey
    var none: LocalizedStringKey?
    @Binding var selection: Model?
    let options: [Model]

    var body: some View {
        Picker(title, selection: $selection) {
            if let none {
                Text(none).tag(Model?.none)
            } else if selection == nil {
                Text("Choisir…").tag(Model?.none)
            }
            ForEach(options) { Text($0.choiceLabel).tag(Optional($0)) }
        }
    }
}

private protocol Choosable {
    var choiceLabel: String { get }
}

extension Person: Choosable {
    fileprivate var choiceLabel: String { isArchived ? String(localized: "\(name) (archivé(e))") : name }
}

extension Project: Choosable {
    fileprivate var choiceLabel: String { isArchived ? String(localized: "\(name) (archivé)") : name }
}

extension PeopleSections {
    /// Archived people are not offered, except the one already on the entry being edited.
    fileprivate func choices(keeping kept: Person?) -> [Person] { current + archived.filter { $0 == kept } }
}

extension ProjectSections {
    /// Archived projects are not offered, except the one already on the entry being edited.
    fileprivate func choices(keeping kept: Project?) -> [Project] {
        investments + familySupport + archived.filter { $0 == kept }
    }
}

extension View {
    fileprivate func creationSheet(
        _ state: AppState, _ sheet: Binding<Sheet?>, onCreate: @escaping (Record) -> Void
    ) -> some View {
        self.sheet(item: sheet) { sheet in
            if sheet == .newProject {
                ProjectSheet(state: state, project: nil, onCreate: onCreate)
            } else {
                PersonSheet(state: state, person: nil, onCreate: onCreate)
            }
        }
    }
}
