import SwiftData
import SwiftUI

@main
struct FasomeeboApp: App {
    private let state: Result<AppState, Error>

    init() {
        state = Result {
            // The unit tests are hosted by the app: they must never open the real database.
            let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            return try AppState(isTesting ? Store.inMemory() : Store.onDisk())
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
        .defaultSize(width: 1040, height: 640)
        .commands {
            if case .success(let state) = state { AppCommands(state: state) }
        }
    }
}

private struct AppCommands: Commands {
    @Bindable var state: AppState

    var body: some Commands {
        // ⌘N and ⌘T are kept for the expense and the transfer.
        CommandGroup(replacing: .newItem) {
            Button("Nouveau projet") { state.sheet = .newProject }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Nouvelle personne") { state.sheet = .newPerson }
                .keyboardShortcut("n", modifiers: [.command, .option])
        }
        CommandGroup(before: .sidebar) {
            Toggle("Afficher les archives", isOn: $state.showsArchived)
        }
    }
}
