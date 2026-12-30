import SwiftUI

struct RootView: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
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
                    case .journal: JournalList(state: state)
                    case .overview, nil: Color.clear.navigationTitle(state.destination?.label ?? "")
                    }
                }
                .navigationSplitViewColumnWidth(
                    min: state.destination == .journal ? 320 : 240, ideal: state.destination == .journal ? 350 : 290)
            } detail: {
                switch state.destination {
                case .projects: ProjectDetail(state: state)
                case .people: PersonDetail(state: state)
                case .journal: JournalDetail(state: state)
                // Placeholder until T9.
                case .overview:
                    ContentUnavailableView(
                        "Bientôt disponible", systemImage: "clock",
                        description: Text("Cet écran arrive dans une prochaine version."))
                case nil: Color.clear
                }
            }
            BackupFailureBanner(backup: state.backup)
        }
        .frame(minWidth: 820, minHeight: 480)
        .sheet(item: $state.sheet) { sheet in
            switch sheet {
            case .newProject: ProjectSheet(state: state, project: nil)
            case .newPerson: PersonSheet(state: state, person: nil)
            case .edit(.project(let project)): ProjectSheet(state: state, project: project)
            case .edit(.person(let person)): PersonSheet(state: state, person: person)
            case .newTransfer: TransferSheet(state: state, transfer: nil)
            case .newExpense: ExpenseSheet(state: state, expense: nil)
            case .editEntry(.transfer(let transfer)): TransferSheet(state: state, transfer: transfer)
            case .editEntry(.expense(let expense)): ExpenseSheet(state: state, expense: expense)
            }
        }
        .deleteAlerts(state)
    }
}
