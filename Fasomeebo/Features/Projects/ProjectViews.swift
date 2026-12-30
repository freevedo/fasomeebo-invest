import SwiftData
import SwiftUI

/// The projects as listed: sorted by name, archived ones apart.
struct ProjectSections {
    let investments: [Project]
    let familySupport: [Project]
    let archived: [Project]

    init(_ projects: [Project]) {
        let sorted = projects.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        investments = sorted.filter { !$0.isArchived && $0.isInvestment }
        familySupport = sorted.filter { !$0.isArchived && !$0.isInvestment }
        archived = sorted.filter(\.isArchived)
    }
}

struct ProjectList: View {
    @Bindable var state: AppState
    @Query private var projects: [Project]

    var body: some View {
        let sections = ProjectSections(projects)
        List(selection: $state.project) {
            section("Investissements", sections.investments)
            section("Soutien familial", sections.familySupport)
            if state.showsArchived { section("Archivés", sections.archived) }
        }
        .navigationTitle("Projets")
        .toolbar { ListToolbar(state: state, newLabel: "Nouveau projet", sheet: .newProject) }
    }

    @ViewBuilder private func section(_ title: LocalizedStringKey, _ projects: [Project]) -> some View {
        if !projects.isEmpty {
            Section(title) {
                ForEach(projects) { project in
                    RecordRow(symbol: project.kind.symbol, name: project.name, subtitle: subtitle(project))
                        .tag(project)
                        .contextMenu { RecordContextMenu(state: state, record: .project(project)) }
                }
            }
        }
    }

    private func subtitle(_ project: Project) -> Text {
        let status = Text("\(project.kind.label) · \(Image(systemName: project.status.symbol)) \(project.status.label)")
        return project.isArchived ? Text("\(status) · \(Image(systemName: "archivebox")) Archivé") : status
    }
}

struct ProjectDetail: View {
    let state: AppState
    @Query private var projects: [Project]
    @Query private var expenses: [Expense]

    var body: some View {
        content.toolbar { DetailToolbar(state: state, record: state.project.map(Record.project)) }
    }

    @ViewBuilder private var content: some View {
        if let project = state.project {
            Form {
                DetailHeader(
                    name: project.name,
                    subtitle: project.isArchived ? Text("\(project.kind.label) · Archivé") : Text(project.kind.label))
                ArchivedSection(
                    state: state, record: .project(project), title: "Ce projet est archivé",
                    footer: "Il est masqué de la liste tant que les archives ne sont pas affichées.")
                Section {
                    if let spent = Balances.spent(on: project, expenses) {
                        // Family support is never called invested.
                        LabeledContent(project.isInvestment ? "Total investi" : "Total dépensé") {
                            Text(AmountText.full(Money(minor: spent, currency: .xof))).foregroundStyle(.primary)
                        }
                        .bold()
                    } else {
                        UnreadableTotal()
                    }
                }
                Section {
                    LabeledContent("Type", value: project.kind.label)
                    LabeledContent("Statut") {
                        Text("\(Image(systemName: project.status.symbol)) \(project.status.label)")
                    }
                    LabeledContent("Début", value: longDate(project.startDay))
                    LabeledContent("Lieu", value: project.location ?? String(localized: "Non renseigné"))
                    LabeledContent("Compte comme investissement") { Text(project.isInvestment ? "Oui" : "Non") }
                }
                if let details = project.details {
                    Section("Détails") { Text(details).textSelection(.enabled) }
                }
            }
            .formStyle(.grouped)
        } else if projects.allSatisfy(\.isArchived), projects.isEmpty || !state.showsArchived {
            EmptyListView(
                state: state, title: "Aucun projet", symbol: "folder",
                description: "Ajoutez un terrain, un chantier, une plantation ou toute autre dépense à suivre.",
                newLabel: "Nouveau projet", sheet: .newProject, hasArchived: !projects.isEmpty)
        } else {
            ContentUnavailableView("Aucun projet sélectionné", systemImage: "folder")
        }
    }
}

struct ProjectSheet: View {
    let state: AppState
    let project: Project?
    /// Called with a new project, which is otherwise selected in its list.
    let onCreate: ((Record) -> Void)?
    @State private var name: String
    @State private var kind: ProjectKind
    @State private var status: ProjectStatus
    @State private var start: Date
    @State private var isInvestment: Bool
    @State private var location: String
    @State private var details: String

    init(state: AppState, project: Project?, onCreate: ((Record) -> Void)? = nil) {
        self.state = state
        self.onCreate = onCreate
        self.project = project
        _name = State(initialValue: project?.name ?? "")
        _kind = State(initialValue: project?.kind ?? .other)
        _status = State(initialValue: project?.status ?? .active)
        _start = State(initialValue: project.flatMap { Day(rawValue: $0.startDay)?.date } ?? .now)
        _isInvestment = State(initialValue: project?.isInvestment ?? true)
        _location = State(initialValue: project?.location ?? "")
        _details = State(initialValue: project?.details ?? "")
    }

    var body: some View {
        RecordSheet(
            title: project == nil ? "Nouveau projet" : "Modifier le projet", isNew: project == nil,
            save: save, onCreate: onCreate ?? { state.select($0) }
        ) { refusals in
            Section {
                NameField(name: $name, refusals: refusals)
                Picker("Type", selection: $kind) {
                    ForEach(ProjectKind.allCases, id: \.self) { Text($0.label) }
                }
                Picker("Statut", selection: $status) {
                    ForEach(ProjectStatus.allCases, id: \.self) { Text($0.label) }
                }
                DatePicker("Début", selection: $start, displayedComponents: .date)
            }
            Section {
                Toggle("Compte comme investissement", isOn: $isInvestment)
            } footer: {
                Text("Désactivez pour le soutien familial\u{00A0}: le projet reste dans la liste, mais n’entre pas dans le total investi.")
                    .foregroundStyle(.secondary)
            }
            Section {
                TextField("Lieu", text: $location, prompt: Text("Facultatif"))
                TextField("Détails", text: $details, prompt: Text("Facultatif"), axis: .vertical)
            }
        }
    }

    private func save() throws -> Record {
        guard let project else {
            return .project(try state.repository.addProject(
                name: name, kind: kind, status: status, startDay: Day(start), isInvestment: isInvestment,
                location: location, details: details))
        }
        try state.repository.update(
            project, name: name, kind: kind, status: status, startDay: Day(start), isInvestment: isInvestment,
            location: location, details: details)
        return .project(project)
    }
}
