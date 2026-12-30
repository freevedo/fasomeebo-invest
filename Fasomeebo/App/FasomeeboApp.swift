import SwiftData
import SwiftUI

@main
struct FasomeeboApp: App {
    private let store: Result<ModelContainer, Error>

    init() {
        store = Result {
            // The unit tests are hosted by the app: they must never open the real database.
            let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            let container = try isTesting ? Store.inMemory() : Store.onDisk()
            try Repository(container).seedOwner()
            return container
        }
    }

    var body: some Scene {
        WindowGroup {
            switch store {
            case .success(let container):
                // Placeholder until the screens of T4 are approved.
                ContentUnavailableView(
                    "Fasomeebo", systemImage: "leaf",
                    description: Text("Les écrans de saisie arrivent dans une prochaine version."))
                    .modelContainer(container)
            case .failure(let error):
                // The file is left untouched so that it can be recovered.
                ContentUnavailableView(
                    "Impossible d’ouvrir la base de données", systemImage: "exclamationmark.triangle",
                    description: Text(error.localizedDescription))
            }
        }
    }
}
