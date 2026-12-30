import SwiftUI

struct RootView: View {
    @Bindable var state: AppState

    var body: some View {
        NavigationSplitView {
            List(Destination.allCases, id: \.self, selection: $state.destination) { destination in
                Label(destination.label, systemImage: destination.symbol)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 190)
        } content: {
            Group {
                switch state.destination {
                case .projects: ProjectList(state: state)
                case .people: PeopleList(state: state)
                case .overview, .journal, nil: Color.clear.navigationTitle(state.destination?.label ?? "")
                }
            }
            .navigationSplitViewColumnWidth(min: 240, ideal: 290)
        } detail: {
            switch state.destination {
            case .projects: ProjectDetail(state: state)
            case .people: PersonDetail(state: state)
            // Placeholder until T5 (journal) and T9 (overview).
            case .overview, .journal:
                ContentUnavailableView(
                    "Bientôt disponible", systemImage: "clock",
                    description: Text("Cet écran arrive dans une prochaine version."))
            case nil: Color.clear
            }
        }
        .frame(minWidth: 820, minHeight: 480)
        .sheet(item: $state.sheet) { sheet in
            switch sheet {
            case .newProject: ProjectSheet(state: state, project: nil)
            case .newPerson: PersonSheet(state: state, person: nil)
            case .edit(.project(let project)): ProjectSheet(state: state, project: project)
            case .edit(.person(let person)): PersonSheet(state: state, person: person)
            }
        }
        .deleteAlerts(state)
    }
}
