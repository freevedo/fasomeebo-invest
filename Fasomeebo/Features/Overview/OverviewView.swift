import SwiftData
import SwiftUI

struct OverviewView: View {
    @Bindable var state: AppState
    @Query private var transfers: [Transfer]
    @Query private var expenses: [Expense]
    @Query private var projects: [Project]
    @Query private var people: [Person]
    @AppStorage("overviewCurrency") private var currency = Currency.xof
    @State private var width: CGFloat = 1000

    var body: some View {
        VStack(spacing: 0) {
            if transfers.isEmpty, expenses.isEmpty {
                NoEntries(state: state, symbol: Destination.overview.symbol)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let filter = state.filter
                let shown = (transfers.map(JournalEntry.transfer) + expenses.map(JournalEntry.expense)).filter { $0.passes(filter) }
                FilterBar(
                    state: state, isWide: isWide, shownCount: shown.count, totalCount: transfers.count + expenses.count)
                Divider()
                if let overview = Overview(transfers, expenses, people: people, filter: filter) {
                    ScrollView {
                        OverviewContent(
                            overview: overview, filter: filter, projects: projects, people: people,
                            style: AmountStyle(currency: currency), isWide: isWide)
                            .padding(20)
                    }
                } else {
                    UnreadableTotal().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear { width = geometry.size.width }
                    .onChange(of: geometry.size.width) { _, new in width = new }
            }
        }
        .navigationTitle(Destination.overview.label)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Picker("Devise", selection: $currency) {
                    ForEach(Currency.allCases, id: \.self) { Text($0.symbol) }
                }
                .pickerStyle(.segmented)
                .help("Devise des montants de cet écran")
            }
        }
    }

    /// Two columns of charts, and the figures on one line.
    private var isWide: Bool { width >= 800 }
}

extension Overview {
    /// Nil when an entry cannot be read: no figure is better than a wrong one.
    init?(_ transfers: [Transfer], _ expenses: [Expense], people: [Person], filter: EntryFilter, today: Day = Day(.now)) {
        guard let owner = people.first(where: { $0.role == .owner }),
              let transfers = try? transfers.map(TransferEntry.init),
              let expenses = try? expenses.map(ExpenseEntry.init) else { return nil }
        self.init(transfers: transfers, expenses: expenses, ownerID: owner.id, filter: filter, today: today)
    }
}

/// Everything below the filter.
struct OverviewContent: View {
    private enum Grouping { case project, category }

    let overview: Overview
    let filter: EntryFilter
    let projects: [Project]
    let people: [Person]
    let style: AmountStyle
    let isWide: Bool
    @State private var grouping = Grouping.project
    @State private var isFlowList = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            figures
            let row = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 20)) : AnyLayout(VStackLayout(spacing: 20))
            row {
                cumulativeCard.zIndex(3)
                monthlyCard.zIndex(2)
            }
            .zIndex(1)
            row {
                spendingCard.zIndex(1)
                balancesCard
            }
            flowCard
        }
    }

    // MARK: Figures

    private var figures: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .topLeading), count: isWide ? 4 : 2)
        let held = heldFigure
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
            Figure(
                title: "Total investi", amount: style.text(overview.investedXOF),
                notes: [periodNote, payer.map { String(localized: "Payé par \($0)") }
                    ?? (overview.support.isEmpty ? nil : String(localized: "Hors soutien familial"))])
            Figure(
                title: "Investi en \(monthName(overview.lastMonth))", amount: style.text(overview.investedLastMonthXOF),
                notes: [
                    overview.lastMonth == Day(.now).month
                        ? String(localized: "Mois en cours") : String(localized: "Dernier mois de la période"),
                ])
            Figure(title: held.title, amount: held.amount, notes: held.notes)
            Figure(
                title: "Frais payés", amount: style.text(overview.feesXOF),
                notes: [
                    payer.map { String(localized: "Par \($0), sur ses envois") } ?? String(localized: "Ni investis, ni détenus"),
                    filter.projectID == nil ? nil : String(localized: "Tous projets"),
                ])
        }
        .card()
    }

    private var heldFigure: (title: LocalizedStringKey, amount: String, notes: [String?]) {
        if isOwnerChosen { return ("Détenu par \(payer ?? "")", "–", [String(localized: "Vous n’avez pas de solde")]) }
        if let payer, overview.owedXOF > 0 { return ("Dû à \(payer)", style.text(overview.owedXOF), [balanceNote]) }
        if let payer { return ("Détenu par \(payer)", style.text(overview.heldXOF), [balanceNote]) }
        let parts = overview.owedXOF == 0
            ? nil : String(localized: "\(style.text(overview.heldXOF)) – \(style.text(overview.owedXOF)) dus")
        return ("Détenu par les autres", style.text(overview.heldXOF - overview.owedXOF), [balanceNote, parts])
    }

    private var payer: String? { people.first { $0.id == filter.personID }?.name }
    private var isOwnerChosen: Bool { people.first { $0.id == filter.personID }?.role == .owner }
    private var periodNote: String {
        if filter.period == .all { return String(localized: "Depuis le début") }
        return String(localized: "Du \(shortDate(overview.days.lowerBound)) au \(shortDate(overview.days.upperBound))")
    }

    /// The day of the balances, which no project filter changes.
    private var balanceNote: String {
        let day = longDate(overview.days.upperBound.rawValue)
        return filter.projectID == nil ? String(localized: "Au \(day)") : String(localized: "Au \(day) · tous projets")
    }

    // MARK: Cards

    private var cumulativeCard: some View {
        ChartCard(
            title: "Combien ai-je investi, et à quelle vitesse\u{00A0}?",
            subtitle: byPayer(String(localized: "Dépenses d’investissement cumulées")),
            summary: "Du \(longDate(overview.days.lowerBound.rawValue)) au \(longDate(overview.days.upperBound.rawValue)). Total\u{00A0}: \(style.spoken(overview.investedXOF))"
        ) {
            if overview.investments.isEmpty { emptyExpenses } else {
                CumulativeChart(overview: overview, style: style).frame(height: 200)
            }
        }
    }

    private var monthlyCard: some View {
        let highest = overview.months.max { $0.totalXOF < $1.totalXOF }
        return ChartCard(
            title: "Quand ai-je investi\u{00A0}?", subtitle: byPayer(String(localized: "Dépenses d’investissement par mois")),
            summary: "Mois le plus élevé\u{00A0}: \(monthName(highest?.id ?? 0)), \(style.spoken(highest?.totalXOF ?? 0))"
        ) {
            if overview.investments.isEmpty { emptyExpenses } else {
                MonthlyChart(months: overview.months, style: style, series: series, seriesID: seriesID).frame(height: 200)
            }
        }
    }

    private var spendingCard: some View {
        let subtitle = filter.projectID.map { String(localized: "Par catégorie, dans \(name($0))") }
            ?? String(localized: "Toutes les dépenses")
        return ChartCard(
            title: "Où va l’argent\u{00A0}?", subtitle: byPayer(subtitle),
            summary: "Investissements\u{00A0}: \(style.spoken(overview.investedXOF)). Soutien familial, non investi\u{00A0}: \(style.spoken(Balances.spent(overview.support)))"
        ) {
            if overview.investments.isEmpty, overview.support.isEmpty { emptyExpenses } else {
                let groups = [rows(overview.investments), rows(overview.support)]
                let largest = groups.joined().map(\.amountXOF).max() ?? 0
                VStack(alignment: .leading, spacing: 8) {
                    group("Investissements", overview.investments, groups[0], largest)
                    if groups.allSatisfy({ !$0.isEmpty }) { Divider() }
                    group("Soutien familial, non investi", overview.support, groups[1], largest)
                }
            }
        } accessory: {
            if filter.projectID == nil {
                Picker("Regrouper par", selection: $grouping) {
                    Text("Projet").tag(Grouping.project)
                    Text("Catégorie").tag(Grouping.category)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    private var balancesCard: some View {
        ChartCard(
            title: "Qui détient encore de l’argent\u{00A0}?",
            subtitle: filter.projectID == nil
                ? String(localized: "Soldes au \(longDate(overview.days.upperBound.rawValue))")
                : String(localized: "Soldes au \(longDate(overview.days.upperBound.rawValue)) · tous projets"),
            summary: "Total\u{00A0}: \(style.spoken(overview.heldXOF - overview.owedXOF))"
        ) {
            if isOwnerChosen {
                EmptyChart(title: "Vous n’avez pas de solde", message: "Le solde ne concerne que les autres personnes.")
            } else if overview.balances.isEmpty {
                EmptyChart(title: "Personne ne détient d’argent", message: "Tout l’argent reçu a été dépensé ou transmis.")
            } else {
                BarList(rows: balanceRows, style: style, largestXOF: max(overview.balances[0].balance.heldXOF, 0), labelWidth: 90)
            }
        }
    }

    private var flowCard: some View {
        ChartCard(
            title: "Quel chemin prend l’argent\u{00A0}?", subtitle: flowSubtitle,
            summary: "Investi\u{00A0}: \(style.spoken(overview.investedXOF)). Soutien familial\u{00A0}: \(style.spoken(Balances.spent(overview.support)))"
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if overview.flow.isEmpty {
                    if overview.flow.returnedXOF > 0 {
                        EmptyChart(title: "Aucun envoi ni dépense", message: "Modifiez ou effacez les filtres.", symbol: "arrow.triangle.branch")
                    } else {
                        EmptyChart(title: "Aucune opération pour ces filtres", message: "Modifiez ou effacez les filtres.", symbol: "arrow.triangle.branch")
                    }
                } else if isFlowList {
                    FlowList(names: names(overview.fullFlow), style: style, isWide: isWide)
                } else {
                    FlowChart(names: names(overview.flow), fullNames: names(overview.fullFlow), style: style, isNarrow: !isWide)
                }
                if overview.flow.returnedXOF > 0 {
                    let names = names(overview.flow)
                    Text("Reçu en retour\u{00A0}: \(style.text(overview.flow.returnedXOF)) (\(overview.flow.returnedBy.map(names.person).joined(separator: ", ")))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        } accessory: {
            if !overview.flow.isEmpty {
                Picker("Présentation", selection: $isFlowList) {
                    Text("Schéma").tag(false)
                    Text("Liste").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    private func names(_ flow: Flow) -> FlowNames {
        FlowNames(flow: flow, people: people, projects: projects, filter: filter, days: overview.days, colors: colors)
    }

    private var flowSubtitle: String {
        if let project = filter.projectID {
            return byPayer(String(localized: "Dépenses par payeur, dans \(name(project)) · un transfert n’a pas de projet"))
        }
        let text = filter.period == .all
            ? String(localized: "Transferts et dépenses, depuis le début")
            : String(localized: "Transferts et dépenses, du \(shortDate(overview.days.lowerBound)) au \(shortDate(overview.days.upperBound))")
        return payer.map { "\(text) · \($0)" } ?? text
    }

    @ViewBuilder private var emptyExpenses: some View {
        if filter.isActive {
            EmptyChart(title: "Aucune dépense pour ces filtres", message: "Modifiez ou effacez les filtres.")
        } else if !overview.support.isEmpty {
            EmptyChart(title: "Aucune dépense d’investissement", message: "Le soutien familial n’est pas compté comme investi.")
        } else {
            EmptyChart(
                title: "Aucune dépense pour l’instant",
                message: "L’argent envoyé compte comme investi une fois dépensé pour un projet.")
        }
    }

    @ViewBuilder private func group(
        _ title: LocalizedStringKey, _ expenses: [ExpenseEntry], _ rows: [BarList.Row], _ largest: Int64
    ) -> some View {
        if !rows.isEmpty {
            HStack {
                Text(title)
                Spacer()
                Text(style.text(Balances.spent(expenses))).monospacedDigit()
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(.secondary)
            BarList(rows: rows, style: style, largestXOF: largest)
        }
    }

    // MARK: Series

    private var colors: ProjectColors { ProjectColors(projects) }
    private static let others = ProjectColors.palette.count

    private func seriesID(_ project: UUID?) -> Int { project.flatMap { colors.slots[$0] } ?? Self.others }

    private var series: [MonthlyChart.Series] {
        let used = Dictionary(grouping: Overview.shares(overview.investments, by: \.projectID)) { seriesID($0.key) }
        return used.sorted { $0.key < $1.key }.map { id, shares in
            // A single project keeps its name, even in grey.
            let name = shares.count == 1 ? name(shares[0].key) : String(localized: "Autres")
            return .init(id: id, name: name, color: colors.color(shares[0].key))
        }
    }

    private func rows(_ expenses: [ExpenseEntry]) -> [BarList.Row] {
        if filter.projectID != nil || grouping == .category {
            return Overview.shares(expenses, by: \.category).map { share in
                let color = expenses[0].isInvestment
                    ? filter.projectID.map(colors.color) ?? ProjectColors.neutral : ProjectColors.grey
                return row(share.key.rawValue, share.key.label, share.amountXOF, color)
            }
        }
        return Overview.shares(expenses, by: \.projectID).map { share in
            let categories = Overview.shares(expenses.filter { $0.projectID == share.key }, by: \.category)
            var row = row(
                share.key?.uuidString ?? "", name(share.key), share.amountXOF,
                expenses[0].isInvestment ? colors.color(share.key) : ProjectColors.grey)
            row.detail = ChartDetail(
                title: row.label, lines: categories.map { .init(label: $0.key.label, amount: style.text($0.amountXOF)) },
                totalLabel: String(localized: "Total"), total: row.amountText)
            return row
        }
    }

    private func row(_ id: String, _ label: String, _ amount: Int64, _ color: Color) -> BarList.Row {
        .init(id: id, label: label, amountXOF: amount, amountText: style.text(amount), spoken: style.spoken(amount), color: color)
    }

    private var balanceRows: [BarList.Row] {
        overview.balances.map { personID, balance in
            let name = people.first { $0.id == personID }?.name ?? String(localized: "Non renseigné")
            let held = balance.heldXOF, isOwed = held < 0
            return .init(
                id: personID.uuidString, label: name, amountXOF: held,
                amountText: isOwed ? String(localized: "Vous lui devez \(style.text(-held))") : style.text(held),
                spoken: isOwed ? String(localized: "Vous lui devez \(style.spoken(-held))") : style.spoken(held),
                color: ProjectColors.neutral,
                detail: .balance(name, balance, style))
        }
    }

    private func name(_ project: UUID?) -> String {
        projects.first { $0.id == project }?.name ?? String(localized: "Non renseigné")
    }

    private func byPayer(_ text: String) -> String {
        payer.map { String(localized: "\(text) · payé par \($0)") } ?? text
    }
}

// MARK: Pieces

private struct Figure: View {
    let title: LocalizedStringKey
    let amount: String
    let notes: [String?]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(amount).font(.title2.bold()).monospacedDigit().minimumScaleFactor(0.7)
            ForEach(notes.compactMap { $0 }, id: \.self) { note in
                Text(note).font(.callout).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

private struct ChartCard<Content: View, Accessory: View>: View {
    let title: LocalizedStringKey
    let subtitle: String
    /// Read by VoiceOver on reaching the chart.
    let summary: LocalizedStringKey
    @ViewBuilder let content: Content
    @ViewBuilder let accessory: Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                    Text(subtitle).font(.callout).foregroundStyle(.secondary).accessibilityValue(Text(summary))
                }
                Spacer(minLength: 8)
                accessory
            }
            .padding(.horizontal, 4)
            content.card()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension ChartCard where Accessory == EmptyView {
    init(title: LocalizedStringKey, subtitle: String, summary: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(title: title, subtitle: subtitle, summary: summary, content: content, accessory: { EmptyView() })
    }
}

private struct EmptyChart: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var symbol = "chart.bar"

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).fontWeight(.semibold)
            Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 160)
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    func card() -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)).strokeBorder(.separator)
            }
    }
}

/// Shown by the overview and the journal until something is entered.
struct NoEntries: View {
    @Bindable var state: AppState
    let symbol: String

    var body: some View {
        ContentUnavailableView {
            Label("Aucune opération", systemImage: symbol)
        } description: {
            Text("Ajoutez l’argent envoyé (transfert) ou dépensé pour un projet (dépense).")
        } actions: {
            HStack {
                Button("Nouveau transfert") { state.sheet = .newTransfer }
                Button("Nouvelle dépense") { state.sheet = .newExpense }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}
