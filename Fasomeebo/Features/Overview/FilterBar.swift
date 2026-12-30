import SwiftData
import SwiftUI

struct FilterBar: View {
    @Bindable var state: AppState
    let isWide: Bool
    let shownCount: Int
    let totalCount: Int
    @Query private var projects: [Project]
    @Query private var people: [Person]
    @State private var isPickingDays = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal.decrease.circle" + (state.filter.isActive ? ".fill" : ""))
                .foregroundStyle(state.filter.isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .accessibilityHidden(true)
            periodMenu
            projectMenu
            personMenu
            if state.filter.isActive {
                Button(isWide ? "Effacer les filtres" : "Effacer") { state.filter = EntryFilter() }
                    .fixedSize()
            }
            Spacer(minLength: 0)
            if isWide {
                Text(state.filter.isActive ? "\(entryCount(shownCount)) sur \(totalCount)" : entryCount(totalCount))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var periodMenu: some View {
        FilterMenu(title: "Période", value: state.filter.period.label, isActive: state.filter.period != .all) {
            choice("Toutes les périodes", state.filter.period == .all) { state.filter.period = .all }
            Divider()
            ForEach([EntryFilter.Period.thisMonth, .thisYear, .last12Months], id: \.label) { period in
                choice(period.label, state.filter.period == period) { state.filter.period = period }
            }
            Divider()
            choice(String(localized: "Personnalisée…"), customDays != nil) {
                if customDays == nil {
                    let today = Day(.now)
                    state.filter.period = .custom((state.filter.days(today: today) ?? today.startOfMonth()...today))
                }
                isPickingDays = true
            }
        }
        .popover(isPresented: $isPickingDays, arrowEdge: .bottom) {
            Form {
                DatePicker("Du", selection: bound(\.lowerBound) { $0...max($0, $1.upperBound) }, displayedComponents: .date)
                DatePicker("Au", selection: bound(\.upperBound) { min($0, $1.lowerBound)...$0 }, displayedComponents: .date)
            }
            .padding()
        }
    }

    private var projectMenu: some View {
        let sections = ProjectSections(projects)
        let selected = projects.first { $0.id == state.filter.projectID }
        return FilterMenu(
            title: "Projet", value: selected?.name ?? String(localized: "Tous les projets"), isActive: selected != nil
        ) {
            choice(String(localized: "Tous les projets"), selected == nil) { state.filter.projectID = nil }
            projectSection("Investissements", sections.investments)
            projectSection("Soutien familial", sections.familySupport)
            projectSection("Archivés", sections.archived)
        }
    }

    private var personMenu: some View {
        let sections = PeopleSections(people)
        let selected = people.first { $0.id == state.filter.personID }
        return FilterMenu(
            title: "Personne", value: selected?.name ?? String(localized: "Toutes les personnes"), isActive: selected != nil
        ) {
            choice(String(localized: "Toutes les personnes"), selected == nil) { state.filter.personID = nil }
            Divider()
            personChoices(sections.current)
            if !sections.archived.isEmpty { Section("Archivés") { personChoices(sections.archived) } }
        }
    }

    @ViewBuilder private func projectSection(_ title: LocalizedStringKey, _ projects: [Project]) -> some View {
        if !projects.isEmpty {
            Section(title) {
                ForEach(projects) { project in
                    choice(project.name, state.filter.projectID == project.id) { state.filter.projectID = project.id }
                }
            }
        }
    }

    private func personChoices(_ people: [Person]) -> some View {
        ForEach(people) { person in
            choice(person.name, state.filter.personID == person.id) { state.filter.personID = person.id }
        }
    }

    /// A toggle shows the check mark of a menu item.
    private func choice(_ label: String, _ isOn: Bool, _ action: @escaping () -> Void) -> some View {
        Toggle(label, isOn: Binding(get: { isOn }, set: { _ in action() }))
    }

    private var customDays: ClosedRange<Day>? {
        if case .custom(let days) = state.filter.period { days } else { nil }
    }

    private func bound(
        _ side: KeyPath<ClosedRange<Day>, Day>, _ moved: @escaping (Day, ClosedRange<Day>) -> ClosedRange<Day>
    ) -> Binding<Date> {
        Binding {
            (customDays?[keyPath: side] ?? Day(.now)).date
        } set: { date in
            if let days = customDays { state.filter.period = .custom(moved(Day(date), days)) }
        }
    }
}

private struct FilterMenu<Items: View>: View {
    let title: LocalizedStringKey
    let value: String
    let isActive: Bool
    @ViewBuilder let items: Items

    var body: some View {
        Menu { items } label: { Text(value).fontWeight(isActive ? .semibold : .regular) }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .lineLimit(1)
            .fixedSize(horizontal: value.count < 28, vertical: true)
            .overlay {
                if isActive { RoundedRectangle(cornerRadius: 6).strokeBorder(.tint, lineWidth: 2).allowsHitTesting(false) }
            }
            .accessibilityLabel(Text(title))
            .accessibilityValue(value)
    }
}

/// Above the journal while the filter hides entries.
struct FilterStrip: View {
    @Bindable var state: AppState
    let shownCount: Int
    let totalCount: Int
    @Query private var projects: [Project]
    @Query private var people: [Person]

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill").foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(names).fontWeight(.semibold)
                Group {
                    if state.filter.projectID == nil {
                        Text("\(entryCount(shownCount)) sur \(totalCount)")
                    } else {
                        Text("\(entryCount(shownCount)) sur \(totalCount), dépenses seulement")
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .lineLimit(2)
            Spacer(minLength: 0)
            Button("Effacer") { state.filter = EntryFilter() }
                .help("Effacer les filtres")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var names: String {
        [
            state.filter.period == .all ? nil : state.filter.period.label,
            projects.first { $0.id == state.filter.projectID }?.name, people.first { $0.id == state.filter.personID }?.name,
        ].compactMap { $0 }.joined(separator: " · ")
    }
}
