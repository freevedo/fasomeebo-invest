import QuickLook
import SwiftData
import SwiftUI

/// Everything about one project: total, spending per month, receipts and expenses.
struct ProjectPage: View {
    let state: AppState
    let project: Project
    let colors: ProjectColors
    @Query private var allExpenses: [Expense]
    @Query private var allTransfers: [Transfer]
    @State private var isInfoOpen: Bool
    @State private var isTransfersOpen = false
    @State private var showsMissingOnly = false
    @State private var preview: URL?
    @State private var previews: [URL] = []

    init(state: AppState, project: Project, colors: ProjectColors) {
        self.state = state
        self.project = project
        self.colors = colors
        // With no expense, there is nothing else to read.
        _isInfoOpen = State(initialValue: (project.expenses ?? []).isEmpty)
    }

    var body: some View {
        let expenses = allExpenses.filter { $0.project == project }
        let transfers = allTransfers.filter { $0.intendedProject == project }
        // Nil when an expense cannot be read.
        let history = ProjectHistory(project, expenses)
        Form {
            DetailHeader(name: project.name, subtitle: subtitle)
            ArchivedSection(
                state: state, record: .project(project), title: "Ce projet est archivé",
                footer: "Il est masqué de la liste tant que les archives ne sont pas affichées.")
            totals(history, count: expenses.count)
            Section {
                Fold(title: "Informations", detail: isInfoOpen ? "" : project.location ?? "", isOpen: $isInfoOpen) { info }
                if !transfers.isEmpty { intended(transfers) }
            }
            if expenses.isEmpty {
                Section("Dépenses") {
                    ContentUnavailableView(
                        "Aucune dépense", systemImage: "cart",
                        description: Text("Ajoutez-en une avec Nouvelle dépense (⌘N) en choisissant ce projet."))
                        .frame(maxWidth: .infinity)
                }
            } else {
                // A single month would be a single bar, equal to the total.
                if let months = history?.months, months.count > 1 { chart(months) }
                receipts(expenses)
                list(expenses, hasTotals: history != nil)
            }
        }
        .formStyle(.grouped)
        .quickLookPreview($preview, in: previews)
    }

    private var subtitle: Text {
        let status = Text("\(project.kind.label) · \(Image(systemName: project.status.symbol)) \(project.status.label)")
        return project.isArchived ? Text("\(status) · Archivé") : status
    }

    // MARK: Figures

    private func totals(_ history: ProjectHistory?, count: Int) -> some View {
        Section {
            if let history {
                // Family support is never called invested.
                LabeledContent(project.isInvestment ? "Total investi" : "Total dépensé") {
                    Text(francs(history.totalXOF)).foregroundStyle(.primary)
                }
                .bold()
                if let days = history.days { LabeledContent("Dépenses", value: span(days, count)) }
            } else {
                UnreadableTotal()
            }
        } footer: {
            if !project.isInvestment {
                Text("Soutien familial\u{00A0}: ce total n’entre pas dans le total investi.").foregroundStyle(.secondary)
            }
        }
    }

    private func span(_ days: ClosedRange<Day>, _ count: Int) -> String {
        let first = longDate(days.lowerBound.rawValue), last = longDate(days.upperBound.rawValue)
        return first == last
            ? String(localized: "\(count), le \(first)") : String(localized: "\(count), du \(first) au \(last)")
    }

    @ViewBuilder private var info: some View {
        LabeledContent("Type", value: project.kind.label)
        LabeledContent("Statut") {
            Text("\(Image(systemName: project.status.symbol)) \(project.status.label)")
        }
        LabeledContent("Début", value: longDate(project.startDay))
        LabeledContent("Lieu", value: project.location ?? String(localized: "Non renseigné"))
        LabeledContent("Compte comme investissement") { Text(project.isInvestment ? "Oui" : "Non") }
        if let details = project.details { LongText(title: "Détails", text: details) }
    }

    private func intended(_ transfers: [Transfer]) -> some View {
        let entries = JournalMonth.months(transfers, [], matching: "").flatMap(\.entries)
        return Fold(
            title: "Transferts prévus pour ce projet",
            detail: entries.count == 1
                ? String(localized: "1, non compté dans le total")
                : String(localized: "\(entries.count), non comptés dans le total"),
            isOpen: $isTransfersOpen
        ) {
            ForEach(entries, id: \.self) { entry in
                EntryLink(
                    entry: entry, title: entry.title,
                    subtitle: [String(entry.day / 10_000), entry.euros.map(AmountText.full)]
                        .compactMap { $0 }.joined(separator: " · "),
                    amountXOF: entry.amountXOF)
            }
            Text("Un transfert déplace l’argent, il ne le dépense pas. Seules les dépenses entrent dans le total du projet.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func chart(_ months: [Overview.Month]) -> some View {
        let style = AmountStyle(currency: .xof)
        let highest = months.max { $0.totalXOF < $1.totalXOF } ?? months[0]
        return Section("Dépenses par mois") {
            MonthlyChart(
                months: months, style: style,
                series: [.init(id: 0, name: project.name, color: colors.color(project.id))], seriesID: { _ in 0 },
                showsLegend: false)
                .frame(height: 150)
                .padding(.vertical, 4)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(
                    "Dépenses par mois, de \(monthName(months[0].id)) à \(monthName(months[months.count - 1].id)). Mois le plus élevé\u{00A0}: \(monthName(highest.id)), \(style.spoken(highest.totalXOF))")
        }
    }

    // MARK: Receipts

    private func receipts(_ expenses: [Expense]) -> some View {
        let proven = expenses.filter { !($0.attachments ?? []).isEmpty }
        let entries = JournalMonth.months([], proven, matching: "").flatMap(\.entries)
        let count = entries.reduce(0) { $0 + $1.receiptCount }
        return Section {
            if count == 0 {
                Text("Aucun justificatif. Ouvrez une dépense pour lui en ajouter un.").foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(entries, id: \.self) { entry in
                            ForEach(entry.receipts) { receipt in
                                ReceiptTile(receipt: receipt, entry: entry) { open(receipt, among: entries) } show: {
                                    state.opened = [entry]
                                }
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }
                .frame(height: 122)
            }
        } header: {
            Text(count == 0 ? "Justificatifs" : "Justificatifs (\(count))")
        }
    }

    // shortcut: copies every receipt of the project to show one, move to on-demand preview items if projects reach hundreds of files
    private func open(_ receipt: Attachment, among entries: [JournalEntry]) {
        do {
            let receipts = entries.flatMap(\.receipts)
            previews = try receipts.map(ReceiptPreview.write)
            preview = receipts.firstIndex(of: receipt).map { previews[$0] }
        } catch { state.failure = error.localizedDescription }
    }

    // MARK: Expenses

    @ViewBuilder private func list(_ expenses: [Expense], hasTotals: Bool) -> some View {
        let missing = expenses.filter { ($0.attachments ?? []).isEmpty }
        let hasChoice = !missing.isEmpty && missing.count < expenses.count
        let isMissingOnly = hasChoice && showsMissingOnly
        SectionTitle(title: "Dépenses") {
            if hasChoice {
                Picker("Dépenses affichées", selection: $showsMissingOnly) {
                    Text("Toutes (\(expenses.count))").tag(false)
                    Text("Sans justificatif (\(missing.count))").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
        EntryHistory(
            months: JournalMonth.months([], isMissingOnly ? missing : expenses, matching: ""),
            figure: { hasTotals ? $0.spentXOF.map(francs) : nil },
            moreTitle: { count in
                count == 1
                    ? String(localized: "Afficher la dépense précédente")
                    : String(localized: "Afficher les \(count) dépenses précédentes")
            }
        ) { entry in
            if case .expense(let expense) = entry {
                EntryLink(entry: entry, title: expense.category.label, subtitle: payment(expense), amountXOF: expense.amountXOF)
            }
        }
    }

    private func payment(_ expense: Expense) -> String {
        let payer = expense.payer?.name ?? String(localized: "Non renseigné")
        return [String(localized: "Payé par \(payer)"), expense.supplier].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The picture opens the receipt; the date below it opens the expense.
private struct ReceiptTile: View {
    let receipt: Attachment
    let entry: JournalEntry
    let open: () -> Void
    let show: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: open) {
                ReceiptThumbnail(receipt: receipt, size: CGSize(width: 112, height: 78)).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(receipt.fileName)
            .accessibilityLabel("Afficher le justificatif \(receipt.fileName), \(category), \(longDate(entry.day))")
            Button(action: show) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(Day(rawValue: entry.day).map(shortDay) ?? "–").fontWeight(.medium)
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(category).foregroundStyle(.secondary).lineLimit(1)
                }
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Voir la dépense")
            .accessibilityLabel("Voir la dépense du \(longDate(entry.day)), \(category)")
        }
        .frame(width: 112)
        .contextMenu {
            Button("Afficher", systemImage: "eye", action: open)
            Button("Voir la dépense", systemImage: "cart", action: show)
        }
    }

    private var category: String {
        if case .expense(let expense) = entry { expense.category.label } else { "" }
    }
}
