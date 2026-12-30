import SwiftData
import SwiftUI

struct JournalList: View {
    @Bindable var state: AppState
    @Query private var transfers: [Transfer]
    @Query private var expenses: [Expense]

    var body: some View {
        let months = JournalMonth.months(transfers, expenses, matching: state.search, filter: state.filter)
        List(selection: $state.entry) {
            ForEach(months) { month in
                Section(month.title) {
                    ForEach(month.entries, id: \.self) { EntryRow(entry: $0) }
                }
            }
        }
        .contextMenu(forSelectionType: JournalEntry.self) { entries in
            if let entry = entries.first {
                Button("Modifier", systemImage: "pencil") { state.sheet = .editEntry(entry) }
                Divider()
                Button("Supprimer…", systemImage: "trash") { state.deletingEntry = entry }
            }
        } primaryAction: { entries in
            // Double click, or Return.
            state.sheet = entries.first.map(Sheet.editEntry)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if state.filter.isActive {
                FilterStrip(
                    state: state, shownCount: months.reduce(0) { $0 + $1.entries.count },
                    totalCount: transfers.count + expenses.count)
            }
        }
        .navigationTitle("Journal")
        .toolbar {
            ToolbarItemGroup {
                Button("Transfert", systemImage: "plus") { state.sheet = .newTransfer }
                    .labelStyle(.titleAndIcon)
                    .help("Nouveau transfert")
                    .accessibilityLabel("Nouveau transfert")
                Button("Dépense", systemImage: "plus") { state.sheet = .newExpense }
                    .labelStyle(.titleAndIcon)
                    .help("Nouvelle dépense")
                    .accessibilityLabel("Nouvelle dépense")
            }
        }
    }
}

private struct EntryRow: View {
    let entry: JournalEntry

    var body: some View {
        HStack(alignment: .top) {
            RecordRow(symbol: entry.symbol, name: entry.title, subtitle: Text(subtitle))
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(AmountText.full(Money(minor: entry.amountXOF, currency: .xof)))
                if let euros = entry.euros {
                    Text(AmountText.full(euros)).font(.callout).foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .padding(.vertical, 4)
        }
        .accessibilityElement(children: .combine)
        .listItemTint(.monochrome)
    }

    private var subtitle: String {
        let day = Day(rawValue: entry.day)?.date.formatted(.dateTime.day().month(.abbreviated))
        var parts = [day ?? String(localized: "Date inconnue"), entry.kindLabel]
        if case .expense(let expense) = entry, let payer = expense.payer { parts.append(payer.name) }
        return parts.joined(separator: " · ")
    }
}

struct JournalDetail: View {
    @Bindable var state: AppState
    @Query private var transfers: [Transfer]
    @Query private var expenses: [Expense]

    var body: some View {
        content
            .toolbar {
                // Pushes the actions to the trailing edge.
                ToolbarItem(placement: .primaryAction) { Spacer() }
                ToolbarItem(placement: .primaryAction) {
                    Button("Modifier", systemImage: "pencil") { state.sheet = state.entry.map(Sheet.editEntry) }
                        .labelStyle(.titleAndIcon)
                        .disabled(state.entry == nil)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Supprimer…", systemImage: "trash") { state.deletingEntry = state.entry }
                        .help("Supprimer…")
                        .disabled(state.entry == nil)
                }
            }
            .searchable(
                text: $state.search, isPresented: $state.isSearching, placement: .toolbar, prompt: "Rechercher")
    }

    @ViewBuilder private var content: some View {
        if let entry = state.entry {
            Form {
                DetailHeader(
                    name: entry.title, subtitle: Text("\(Image(systemName: entry.symbol)) \(entry.kindLabel)"))
                switch entry {
                case .transfer(let transfer): TransferSections(transfer: transfer)
                case .expense(let expense): ExpenseSections(expense: expense)
                }
            }
            .formStyle(.grouped)
        } else if transfers.isEmpty, expenses.isEmpty {
            NoEntries(state: state, symbol: Destination.journal.symbol)
        } else if !JournalMonth.months(transfers, expenses, matching: state.search, filter: state.filter).isEmpty {
            ContentUnavailableView("Aucune opération sélectionnée", systemImage: Destination.journal.symbol)
        } else if state.filter.isActive {
            ContentUnavailableView {
                Label("Aucun résultat", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("Des filtres sont actifs.")
            } actions: {
                Button("Effacer les filtres") { state.filter = EntryFilter() }
            }
        } else {
            ContentUnavailableView(
                "Aucun résultat pour «\u{00A0}\(state.search)\u{00A0}»", systemImage: "magnifyingglass",
                description: Text("Vérifiez l’orthographe ou lancez une nouvelle recherche."))
        }
    }
}

private struct TransferSections: View {
    let transfer: Transfer

    var body: some View {
        Section {
            LabeledContent("Montant", value: amount(transfer.amountMinor))
            LabeledContent("Frais", value: amount(transfer.feeMinor))
            LabeledContent("Reçu", value: AmountText.full(Money(minor: transfer.receivedXOF, currency: .xof)))
        }
        Section {
            LabeledContent("De", value: orUnknown(transfer.sender?.name))
            LabeledContent("À", value: orUnknown(transfer.recipient?.name))
            LabeledContent("Date", value: longDate(transfer.day))
        }
        Section {
            LabeledContent("Moyen", value: transfer.method?.label ?? String(localized: "Non précisé"))
            LabeledContent("Projet prévu", value: transfer.intendedProject?.name ?? String(localized: "Aucun"))
        }
        NoteSection(note: transfer.note)
    }

    private func amount(_ minor: Int64?) -> String {
        guard let minor, let currency = Currency(rawValue: transfer.currencyRaw) else { return orUnknown(nil) }
        return AmountText.full(Money(minor: minor, currency: currency))
    }
}

private struct ExpenseSections: View {
    let expense: Expense

    var body: some View {
        Section {
            LabeledContent("Montant", value: AmountText.full(Money(minor: expense.amountXOF, currency: .xof)))
            LabeledContent("Projet", value: orUnknown(expense.project?.name))
            LabeledContent("Catégorie", value: expense.category.label)
            LabeledContent("Payé par", value: orUnknown(expense.payer?.name))
            LabeledContent("Date", value: longDate(expense.day))
        }
        Section {
            LabeledContent("Fournisseur", value: orUnknown(expense.supplier))
        }
        NoteSection(note: expense.note)
    }
}

private struct NoteSection: View {
    let note: String?

    var body: some View {
        if let note {
            Section("Note") { Text(note).textSelection(.enabled) }
        }
    }
}

private func orUnknown(_ text: String?) -> String { text ?? String(localized: "Non renseigné") }
