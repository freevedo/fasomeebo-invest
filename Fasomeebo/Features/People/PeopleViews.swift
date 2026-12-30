import SwiftData
import SwiftUI

/// The people as listed: the owner first, then by name, archived ones apart.
struct PeopleSections {
    let current: [Person]
    let archived: [Person]

    init(_ people: [Person]) {
        let sorted = people.sorted {
            if ($0.role == .owner) != ($1.role == .owner) { return $0.role == .owner }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        current = sorted.filter { !$0.isArchived }
        archived = sorted.filter(\.isArchived)
    }

    /// Archived people still holding or owed money stay listed, so that it is not forgotten.
    func listedArchived(all: Bool, balances: [UUID: PersonBalance]?) -> [Person] {
        archived.filter { all || (balances?[$0.id]?.heldXOF ?? 0) != 0 }
    }
}

struct PeopleList: View {
    @Bindable var state: AppState
    @Query private var people: [Person]
    @Query private var transfers: [Transfer]
    @Query private var expenses: [Expense]

    var body: some View {
        let sections = PeopleSections(people)
        let balances = Balances.byPerson(transfers, expenses, people: people)
        let archived = sections.listedArchived(all: state.showsArchived, balances: balances)
        List(selection: $state.person) {
            ForEach(sections.current) { row($0, held: balances?[$0.id]?.heldXOF) }
            if !archived.isEmpty {
                Section("Archivés") { ForEach(archived) { row($0, held: balances?[$0.id]?.heldXOF) } }
            }
        }
        .navigationTitle("Personnes")
        .toolbar { ListToolbar(state: state, newLabel: "Nouvelle personne", sheet: .newPerson) }
    }

    private func row(_ person: Person, held: Int64?) -> some View {
        HStack(alignment: .top) {
            RecordRow(
                symbol: "person.crop.circle", name: person.name,
                subtitle: person.isArchived
                    ? Text("\(person.role.label) · \(Image(systemName: "archivebox")) Archivé(e)") : Text(person.role.label))
            if let held, held != 0 {
                Spacer()
                Text(AmountText.full(Money(minor: held, currency: .xof)))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.vertical, 4)
            }
        }
        .accessibilityElement(children: .combine)
        .listItemTint(.monochrome)
        .tag(person)
        .contextMenu { RecordContextMenu(state: state, record: .person(person)) }
    }
}

struct PersonDetail: View {
    let state: AppState
    @Query private var people: [Person]
    @Query private var transfers: [Transfer]
    @Query private var expenses: [Expense]

    private var others: [Person] { people.filter { $0.role != .owner } }

    var body: some View {
        content.toolbar { DetailToolbar(state: state, record: state.person.map(Record.person)) }
    }

    @ViewBuilder private var content: some View {
        let balances = Balances.byPerson(transfers, expenses, people: people)
        if let person = state.person {
            Form {
                DetailHeader(
                    name: person.name,
                    subtitle: person.isArchived ? Text("\(person.role.label) · Archivé(e)") : Text(person.role.label))
                ArchivedSection(
                    state: state, record: .person(person), title: "Cette personne est archivée",
                    footer: (balances?[person.id]?.heldXOF ?? 0) == 0
                        ? "Elle est masquée de la liste tant que les archives ne sont pas affichées."
                        : "Elle reste dans la liste tant que son solde n’est pas à zéro.")
                if person.role != .owner {
                    BalanceSection(balance: balances.map { $0[person.id] ?? PersonBalance() })
                }
                Section {
                    LabeledContent("Rôle", value: person.role.label)
                    LabeledContent("Téléphone", value: person.phone ?? String(localized: "Non renseigné"))
                }
                Section("Note") {
                    if let note = person.note {
                        Text(note).textSelection(.enabled)
                    } else {
                        Text("Non renseigné").foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
        } else if others.allSatisfy(\.isArchived),
                  PeopleSections(people).listedArchived(all: state.showsArchived, balances: balances).isEmpty {
            EmptyListView(
                state: state, title: "Ajoutez une première personne", symbol: "person.2",
                description: "Les personnes sont celles qui reçoivent ou dépensent l’argent\u{00A0}: famille, gérant, employés.",
                newLabel: "Nouvelle personne", sheet: .newPerson, hasArchived: !others.isEmpty)
        } else {
            ContentUnavailableView("Aucune personne sélectionnée", systemImage: "person.2")
        }
    }
}

private struct BalanceSection: View {
    /// Nil when an entry cannot be read.
    let balance: PersonBalance?

    var body: some View {
        Section {
            if let balance {
                LabeledContent("Reçu", value: francs(balance.receivedXOF))
                LabeledContent("Transmis, frais compris", value: francs(balance.passedOnXOF))
                LabeledContent("Dépensé", value: francs(balance.spentXOF))
                LabeledContent(balance.heldXOF < 0 ? "Vous lui devez" : "Détient") {
                    Text(francs(abs(balance.heldXOF))).foregroundStyle(.primary)
                }
                .bold()
            } else {
                UnreadableTotal()
            }
        }
    }

    private func francs(_ amount: Int64) -> String { AmountText.full(Money(minor: amount, currency: .xof)) }
}

struct PersonSheet: View {
    let state: AppState
    let person: Person?
    /// Called with a new person, which is otherwise selected in its list.
    let onCreate: ((Record) -> Void)?
    @State private var name: String
    @State private var role: PersonRole
    @State private var phone: String
    @State private var note: String

    init(state: AppState, person: Person?, onCreate: ((Record) -> Void)? = nil) {
        self.state = state
        self.onCreate = onCreate
        self.person = person
        _name = State(initialValue: person?.name ?? "")
        _role = State(initialValue: person?.role ?? .other)
        _phone = State(initialValue: person?.phone ?? "")
        _note = State(initialValue: person?.note ?? "")
    }

    private var isOwner: Bool { person?.role == .owner }

    var body: some View {
        RecordSheet(
            title: person == nil ? "Nouvelle personne" : "Modifier la personne", isNew: person == nil,
            save: save, onCreate: onCreate ?? { state.select($0) }
        ) { refusals in
            Section {
                NameField(name: $name, refusals: refusals)
                if isOwner {
                    LabeledContent("Rôle") { Label(role.label, systemImage: "lock.fill") }
                } else {
                    Picker("Rôle", selection: $role) {
                        ForEach(PersonRole.allCases.filter { $0 != .owner }, id: \.self) { Text($0.label) }
                    }
                }
            } footer: {
                if isOwner {
                    Text("Le rôle du propriétaire ne peut pas être changé. Son nom, si.").foregroundStyle(.secondary)
                }
            }
            Section {
                TextField("Téléphone", text: $phone, prompt: Text("Facultatif"))
                TextField("Note", text: $note, prompt: Text("Facultatif"), axis: .vertical)
            }
        }
    }

    private func save() throws -> Record {
        guard let person else {
            return .person(try state.repository.addPerson(name: name, role: role, phone: phone, note: note))
        }
        try state.repository.update(person, name: name, role: role, phone: phone, note: note)
        return .person(person)
    }
}
