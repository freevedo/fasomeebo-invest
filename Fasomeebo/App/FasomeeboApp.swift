import SwiftData
import SwiftUI

@main
struct FasomeeboApp: App {
    private let state: Result<AppState, Error>

    init() {
        state = Result {
            // Unit tests are hosted by the app and UI tests launch it: they must never open the real database.
            let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
                || ProcessInfo.processInfo.arguments.contains("--in-memory")
            let state = try AppState(isTesting ? Store.inMemory() : Store.onDisk())
            if !isTesting {
                state.backup.start()
                ReceiptPreview.removeAll()
            }
            return state
        }
    }

    var body: some Scene {
        // One window: the selection and the sheets are shared by the whole app.
        Window("Fasomeebo", id: "main") {
            switch state {
            case .success(let state):
                RootView(state: state)
                    .modelContainer(state.container)
            case .failure(let error):
                // The file is left untouched so that it can be recovered.
                ContentUnavailableView(
                    "Impossible d’ouvrir la base de données", systemImage: "exclamationmark.triangle",
                    description: Text(error.localizedDescription))
            }
        }
        .defaultSize(width: 1200, height: 800)
        .commands {
            if case .success(let state) = state { AppCommands(state: state) }
        }
        Settings {
            if case .success(let state) = state { SettingsView(backup: state.backup, repository: state.repository) }
        }
    }
}

private struct AppCommands: Commands {
    @Bindable var state: AppState

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Group {
                Button("Nouvelle dépense") { state.sheet = .newExpense }
                    .keyboardShortcut("n")
                Button("Nouveau transfert") { state.sheet = .newTransfer }
                    .keyboardShortcut("t")
                Divider()
                Button("Nouveau projet") { state.sheet = .newProject }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Nouvelle personne") { state.sheet = .newPerson }
                    .keyboardShortcut("n", modifiers: [.command, .option])
            }
            // Another sheet would replace the open one and lose what was typed.
            .disabled(state.sheet != nil)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Rechercher dans le journal") {
                state.destination = .journal
                state.isSearching = true
            }
            .keyboardShortcut("f")
            .disabled(state.sheet != nil)
        }
        CommandGroup(before: .sidebar) {
            Toggle("Afficher les archives", isOn: $state.showsArchived)
        }
    }
}
