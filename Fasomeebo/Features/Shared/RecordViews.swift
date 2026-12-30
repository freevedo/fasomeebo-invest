import SwiftUI

/// An icon, a name and a line of secondary text.
struct RecordRow: View {
    let symbol: String
    let name: String
    let subtitle: Text

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).fontWeight(.medium)
                subtitle.font(.callout).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol)
        }
        .listItemTint(.monochrome)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Archive or restore, and delete. Empty for the owner, who can be neither.
struct ArchiveAndDeleteButtons: View {
    let state: AppState
    let record: Record

    var body: some View {
        if !record.isOwner {
            Button(
                record.isArchived ? "Restaurer" : "Archiver",
                systemImage: record.isArchived ? "arrow.uturn.backward" : "archivebox"
            ) { state.setArchived(!record.isArchived, record) }
            Divider()
            Button("Supprimer…", systemImage: "trash") { state.deleting = record }
        }
    }
}

struct RecordContextMenu: View {
    let state: AppState
    let record: Record

    var body: some View {
        Button("Modifier", systemImage: "pencil") { state.sheet = .edit(record) }
        ArchiveAndDeleteButtons(state: state, record: record)
    }
}

struct ListToolbar: ToolbarContent {
    @Bindable var state: AppState
    let newLabel: LocalizedStringKey
    let sheet: Sheet

    var body: some ToolbarContent {
        ToolbarItemGroup {
            Toggle("Afficher les archives", systemImage: "archivebox", isOn: $state.showsArchived)
                .help("Afficher les archives")
            Button(newLabel, systemImage: "plus") { state.sheet = sheet }
                .help(newLabel)
        }
    }
}

/// Always present, even with nothing selected: without an item here, the list's buttons
/// would move over the detail column.
struct DetailToolbar: ToolbarContent {
    let state: AppState
    let record: Record?

    var body: some ToolbarContent {
        // Pushes the actions to the trailing edge.
        ToolbarItem(placement: .primaryAction) { Spacer() }
        ToolbarItem(placement: .primaryAction) {
            Button("Modifier", systemImage: "pencil") { state.sheet = record.map(Sheet.edit) }
                .labelStyle(.titleAndIcon)
                .disabled(record == nil)
        }
        if let record, !record.isOwner {
            ToolbarItem(placement: .primaryAction) {
                Menu("Autres actions", systemImage: "ellipsis.circle") {
                    ArchiveAndDeleteButtons(state: state, record: record)
                }
                .help("Autres actions")
            }
        }
    }
}

/// The name of the selected record, at the top of its form.
struct DetailHeader: View {
    let name: String
    let subtitle: Text

    var body: some View {
        Section {} header: {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.title2.bold()).foregroundStyle(.primary).textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                subtitle.font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

/// In place of a total that an unreadable entry would make wrong.
struct UnreadableTotal: View {
    var body: some View {
        Label("Total indisponible\u{00A0}: une opération du journal est illisible.", systemImage: "exclamationmark.triangle")
    }
}

struct ArchivedSection: View {
    let state: AppState
    let record: Record
    let title: LocalizedStringKey
    let footer: LocalizedStringKey

    var body: some View {
        if record.isArchived {
            Section {
                LabeledContent {
                    Button("Restaurer") { state.setArchived(false, record) }
                } label: {
                    Label(title, systemImage: "archivebox")
                }
            } footer: {
                Text(footer).foregroundStyle(.secondary)
            }
        }
    }
}

/// Fills the detail column when nothing in the list can be selected.
struct EmptyListView: View {
    @Bindable var state: AppState
    let title: LocalizedStringKey
    let symbol: String
    let description: LocalizedStringKey
    let newLabel: LocalizedStringKey
    let sheet: Sheet
    let hasArchived: Bool

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(description)
        } actions: {
            Button(newLabel) { state.sheet = sheet }
                .buttonStyle(.borderedProminent)
            if hasArchived, !state.showsArchived {
                Button("Afficher les archives") { state.showsArchived = true }
            }
        }
    }
}

/// The title, form and buttons of every sheet. Return confirms, Escape cancels.
struct SheetFrame<Fields: View>: View {
    let title: LocalizedStringKey
    let isNew: Bool
    let failure: String?
    let confirm: () -> Void
    @ViewBuilder let fields: Fields
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.headline)
                .padding([.horizontal, .top], 20)
                .accessibilityAddTraits(.isHeader)
            Form {
                fields
                if let failure { ErrorLabel(message: failure) }
            }
            .formStyle(.grouped)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 440)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annuler", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isNew ? "Ajouter" : "Enregistrer", action: confirm)
            }
        }
    }
}

/// A sheet with a required name. A blank name is refused on saving, never while typing.
struct RecordSheet<Fields: View>: View {
    let title: LocalizedStringKey
    let isNew: Bool
    /// Returns the saved record.
    let save: () throws -> Record
    let onCreate: (Record) -> Void
    /// Receives the number of times a blank name was refused, for `NameField`.
    @ViewBuilder let fields: (_ refusals: Int) -> Fields

    @Environment(\.dismiss) private var dismiss
    @State private var refusals = 0
    @State private var failure: String?

    var body: some View {
        SheetFrame(title: title, isNew: isNew, failure: failure, confirm: confirm) { fields(refusals) }
    }

    private func confirm() {
        do {
            let record = try save()
            if isNew { onCreate(record) }
            dismiss()
        } catch let error as ValidationError where error.issues == [.missingName] {
            refusals += 1
        } catch {
            failure = error.localizedDescription
        }
    }
}

struct ErrorLabel: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(.callout)
            .foregroundStyle(.red)
    }
}

/// A field with its error underneath.
struct FieldRow<Content: View>: View {
    let error: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading) {
            content
            if let error { ErrorLabel(message: error) }
        }
    }
}

struct NameField: View {
    @Binding var name: String
    let refusals: Int
    @FocusState private var isFocused: Bool

    private var isRefused: Bool {
        refusals > 0 && name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        FieldRow(error: isRefused ? String(localized: "Le nom est obligatoire.") : nil) {
            TextField("Nom", text: $name, prompt: Text("Obligatoire"))
                .focused($isFocused)
        }
        .onAppear { isFocused = true }
        .onChange(of: refusals) {
            isFocused = true
            AccessibilityNotification.Announcement(String(localized: "Le nom est obligatoire.")).post()
        }
    }
}

extension View {
    func deleteAlerts(_ state: AppState) -> some View { modifier(DeleteAlerts(state: state)) }
}

private struct DeleteAlerts: ViewModifier {
    @Bindable var state: AppState

    func body(content: Content) -> some View {
        content
            .alert(title, isPresented: isPresented($state.deleting), presenting: state.deleting) { record in
                if record.hasEntries {
                    if !record.isArchived {
                        Button("Archiver") { state.setArchived(true, record) }
                    }
                } else {
                    Button("Supprimer", role: .destructive) { state.delete(record) }
                }
                Button("Annuler", role: .cancel) {}
            } message: { record in
                Text(message(record))
            }
            .alert(
                entryTitle, isPresented: isPresented($state.deletingEntry), presenting: state.deletingEntry
            ) { entry in
                Button("Supprimer", role: .destructive) { state.delete(entry) }
                Button("Annuler", role: .cancel) {}
            } message: { entry in
                Text("\(entry.title), \(AmountText.full(Money(minor: entry.amountXOF, currency: .xof))), \(longDate(entry.day)). Cette action est définitive.")
            }
            .alert("L’opération a échoué", isPresented: isPresented($state.failure), presenting: state.failure) { _ in
                Button("OK") {}
            } message: { Text($0) }
    }

    private var entryTitle: LocalizedStringKey {
        if case .expense = state.deletingEntry { "Supprimer cette dépense\u{00A0}?" } else { "Supprimer ce transfert\u{00A0}?" }
    }

    private var title: String {
        guard let record = state.deleting else { return "" }
        return record.hasEntries
            ? String(localized: "Impossible de supprimer «\u{00A0}\(record.name)\u{00A0}»")
            : String(localized: "Supprimer «\u{00A0}\(record.name)\u{00A0}»\u{00A0}?")
    }

    private func message(_ record: Record) -> String {
        switch (record, record.hasEntries, record.isArchived) {
        case (_, false, _):
            String(localized: "Cette action est définitive.")
        case (_, true, true):
            String(localized: "Des transferts ou des dépenses y sont rattachés.")
        case (.project, true, false):
            String(localized: "Des transferts ou des dépenses y sont rattachés. Vous pouvez archiver ce projet\u{00A0}: il sera masqué et ses opérations seront conservées.")
        case (.person, true, false):
            String(localized: "Des transferts ou des dépenses y sont rattachés. Vous pouvez archiver cette personne\u{00A0}: elle sera masquée et ses opérations seront conservées.")
        }
    }

    private func isPresented<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
    }
}
