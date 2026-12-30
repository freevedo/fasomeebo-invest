import SwiftUI

/// Entries by month, newest first. Each opens its own page, in the same place.
struct EntryHistory<Row: View>: View {
    let months: [JournalMonth]
    /// At the end of a month's title.
    let figure: (JournalMonth) -> String?
    let moreTitle: (Int) -> String
    @ViewBuilder let row: (JournalEntry) -> Row
    @State private var showsAll = false

    var body: some View {
        let shown = showsAll ? months : JournalMonth.newest(50, of: months)
        ForEach(shown) { month in
            Section {
                ForEach(month.entries, id: \.self, content: row)
            } header: {
                HStack {
                    Text(month.title)
                    Spacer()
                    if let figure = figure(month) { Text(figure).monospacedDigit().multilineTextAlignment(.trailing) }
                }
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
        let hidden = JournalMonth.count(months) - JournalMonth.count(shown)
        if hidden > 0 {
            Section { Button(moreTitle(hidden)) { showsAll = true } }
        }
    }
}

/// One entry on the page of a project or a person.
struct EntryLink: View {
    let entry: JournalEntry
    var symbol: String?
    let title: String
    let subtitle: String
    var amountXOF: Int64
    /// Shows a plus sign too.
    var isSigned = false

    var body: some View {
        let receipts = entry.receiptCount
        NavigationLink(value: entry) {
            // In a narrow window, the amount goes below the text rather than breaking its words.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    day
                    texts.fixedSize()
                    Spacer(minLength: 8)
                    figures(receipts)
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    day
                    VStack(alignment: .leading, spacing: 4) {
                        texts
                        figures(receipts)
                    }
                    Spacer(minLength: 0)
                }
            }
            .monospacedDigit()
        }
        .accessibilityLabel(spoken(receipts))
    }

    @ViewBuilder private var day: some View {
        Text(Day(rawValue: entry.day).map(shortDay) ?? "–")
            .foregroundStyle(.secondary)
            .frame(width: 56, alignment: .leading)
        if let symbol { Image(systemName: symbol).frame(width: 20) }
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).fontWeight(.medium)
            Text(subtitle).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func figures(_ receipts: Int) -> some View {
        HStack(spacing: 10) {
            if receipts > 0 {
                Label("\(receipts)", systemImage: "paperclip")
                    .labelStyle(.titleAndIcon)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text(amount).foregroundStyle(.primary).lineLimit(1).fixedSize()
        }
    }

    private var amount: String { (isSigned && amountXOF > 0 ? "+" : "") + francs(amountXOF) }

    private func spoken(_ receipts: Int) -> String {
        var amount = AmountStyle(currency: .xof).spoken(abs(amountXOF))
        if isSigned { amount = amountXOF < 0 ? String(localized: "moins \(amount)") : String(localized: "plus \(amount)") }
        var parts = [longDate(entry.day), title, subtitle, amount]
        if receipts > 0 {
            parts.append(receipts == 1 ? String(localized: "1 justificatif") : String(localized: "\(receipts) justificatifs"))
        }
        return parts.joined(separator: ", ")
    }
}

/// A closed row that opens on a click anywhere, not only on its arrow.
struct Fold<Content: View>: View {
    let title: LocalizedStringKey
    let detail: String
    @Binding var isOpen: Bool
    @ViewBuilder let content: Content

    var body: some View {
        // The content follows as rows of the form: inside the group, it would lose their height and separators.
        DisclosureGroup(isExpanded: $isOpen) {} label: {
            HStack {
                Text(title)
                Spacer()
                Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
            }
            .contentShape(.rect)
            .onTapGesture { isOpen.toggle() }
        }
        if isOpen { content }
    }
}

/// A note, inside a `Fold`.
struct LongText: View {
    let title: LocalizedStringKey
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Text(text).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }
}

/// The page of an entry opened from a project or a person.
struct OpenedEntry: View {
    let state: AppState
    let entry: JournalEntry

    var body: some View {
        EntryDetail(state: state, entry: entry)
            .id(entry)
            // The system puts its own back button over the list, not over this page.
            .navigationBarBackButtonHidden()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Retour", systemImage: "chevron.left") { state.opened = [] }
                        .help("Retour")
                        .keyboardShortcut("[")
                }
                EntryToolbar(state: state, entry: entry)
            }
    }
}

/// A title above several sections.
struct SectionTitle<Accessory: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let accessory: Accessory

    var body: some View {
        Section {} header: {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(title).fixedSize().accessibilityAddTraits(.isHeader)
                    Spacer()
                    accessory
                }
                VStack(alignment: .leading) {
                    Text(title).accessibilityAddTraits(.isHeader)
                    accessory
                }
            }
        }
    }
}

func francs(_ amount: Int64) -> String { AmountText.full(Money(minor: amount, currency: .xof)) }

/// "27 déc."
func shortDay(_ day: Day) -> String { day.date.formatted(.dateTime.day().month(.abbreviated)) }
