import AppKit
import SwiftUI

struct SettingsView: View {
    let backup: Backup
    let repository: Repository
    @State private var exportFailure: String?
    @State private var restoreFailure: String?
    @State private var restoring: CheckedBackup?
    @State private var restored: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Dossier") {
                    Text(backup.folder?.path ?? String(localized: "Aucun dossier choisi"))
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                LabeledContent(
                    "Dernière sauvegarde",
                    value: backup.lastBackup?.formatted(date: .long, time: .shortened) ?? String(localized: "Aucune"))
                if let failure = backup.failure { ErrorLabel(message: failure) }
                Button("Choisir le dossier…") {
                    if let url = pickFolder() { backup.choose(url) }
                }
            } header: {
                Text("Sauvegarde quotidienne")
            } footer: {
                Text("Une copie complète est écrite une fois par jour quand l’app est ouverte. Les anciennes copies ne sont jamais remplacées ni supprimées. Elles ne sont pas chiffrées.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("Exporter tout…") {
                    guard let url = pickFolder() else { return }
                    do {
                        exportFailure = nil
                        NSWorkspace.shared.activateFileViewerSelecting([try backup.export(to: url)])
                    } catch {
                        exportFailure = error.localizedDescription
                    }
                }
                if let exportFailure { ErrorLabel(message: exportFailure) }
            } header: {
                Text("Export")
            } footer: {
                Text("Écrit la même copie dans le dossier de votre choix, avec des tableaux CSV pour Excel ou Numbers.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("Restaurer une sauvegarde…") { chooseBackup() }
                if let restoreFailure { ErrorLabel(message: restoreFailure) }
                if let restored {
                    Label("«\u{00A0}\(restored)\u{00A0}» a été restaurée.", systemImage: "checkmark.circle")
                }
            } header: {
                Text("Restauration")
            } footer: {
                Text("Possible seulement dans une app vide, sans projet, sans écriture et sans autre personne que vous. Le nombre d’éléments trouvés est affiché avant la restauration.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .alert(
            "Restaurer «\u{00A0}\(restoring?.name ?? "")\u{00A0}»\u{00A0}?",
            isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }), presenting: restoring
        ) { found in
            Button("Restaurer") { restore(found) }
            Button("Annuler", role: .cancel) {}
        } message: { found in
            Text("Personnes\u{00A0}: \(found.content.people.count)\nProjets\u{00A0}: \(found.content.projects.count)\nTransferts\u{00A0}: \(found.content.transfers.count)\nDépenses\u{00A0}: \(found.content.expenses.count)\nJustificatifs\u{00A0}: \(found.content.attachments.count)")
        }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func chooseBackup() {
        restoreFailure = nil
        restored = nil
        do {
            guard try repository.isEmpty() else { throw RestoreError.notEmpty }
            guard let url = pickFolder() else { return }
            restoring = try CheckedBackup(folder: url)
        } catch {
            restoreFailure = error.localizedDescription
        }
    }

    private func restore(_ found: CheckedBackup) {
        do {
            try repository.restore(found)
            restored = found.name
        } catch {
            restoreFailure = error.localizedDescription
        }
    }

    private func pickFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Choisir")
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// Stays under every screen until a backup succeeds.
struct BackupFailureBanner: View {
    let backup: Backup

    var body: some View {
        if let failure = backup.failure {
            HStack {
                Label("La sauvegarde a échoué\u{00A0}: \(failure)", systemImage: "exclamationmark.triangle.fill")
                Spacer()
                SettingsLink { Text("Réglages…") }
            }
            .padding(10)
            .foregroundStyle(.white)
            // Darker than the system red, for readable white text.
            .background(Color(red: 0.7, green: 0.1, blue: 0.1))
        }
    }
}
