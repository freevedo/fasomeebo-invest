import Observation
import SwiftData

enum Destination: CaseIterable {
    case overview, projects, people, journal
}

/// A project or a person: both are created, edited, archived and deleted the same way.
enum Record: Hashable {
    case project(Project)
    case person(Person)

    var name: String {
        switch self {
        case .project(let project): project.name
        case .person(let person): person.name
        }
    }

    var isArchived: Bool {
        switch self {
        case .project(let project): project.isArchived
        case .person(let person): person.isArchived
        }
    }

    var hasEntries: Bool {
        switch self {
        case .project(let project): project.hasEntries
        case .person(let person): person.hasEntries
        }
    }

    var isOwner: Bool {
        if case .person(let person) = self { person.role == .owner } else { false }
    }
}

enum Sheet: Hashable, Identifiable {
    case newProject, newPerson
    case edit(Record)
    case newTransfer, newExpense
    case editEntry(JournalEntry)

    var id: Self { self }
}

/// What the window shows, and the actions shared by its toolbar, menus and lists.
@MainActor @Observable
final class AppState {
    let container: ModelContainer
    let repository: Repository
    let backup: Backup

    var destination: Destination? = .overview {
        didSet { if destination != oldValue { opened = [] } }
    }
    var project: Project? {
        didSet { if project != oldValue { opened = [] } }
    }
    var person: Person? {
        didSet { if person != oldValue { opened = [] } }
    }
    /// The entry opened from the page of a project or a person, if any.
    var opened: [JournalEntry] = []
    var entry: JournalEntry?
    var sheet: Sheet?
    /// The record whose deletion was asked for, until the alert is answered.
    var deleting: Record?
    var deletingEntry: JournalEntry?
    var failure: String?
    var isSearching = false
    /// Filters the journal. An entry it hides is deselected.
    var search = "" {
        didSet { if entry?.matches(search) == false { entry = nil } }
    }
    /// Applies to the overview and the journal. Off each time the app opens.
    var filter = EntryFilter() {
        didSet { if entry?.passes(filter) == false { entry = nil } }
    }
    var showsArchived = false {
        didSet { if !showsArchived { deselectArchived() } }
    }

    init(_ container: ModelContainer) throws {
        self.container = container
        repository = Repository(container)
        backup = Backup(repository)
        try repository.seedOwner()
    }

    func select(_ record: Record) {
        switch record {
        case .project(let project):
            destination = .projects
            self.project = project
        case .person(let person):
            destination = .people
            self.person = person
        }
    }

    func select(_ entry: JournalEntry) {
        destination = .journal
        if !entry.matches(search) { search = "" }
        if !entry.passes(filter) { filter = EntryFilter() }
        self.entry = entry
    }

    func setArchived(_ isArchived: Bool, _ record: Record) {
        attempt {
            switch record {
            case .project(let project): try repository.setArchived(isArchived, project)
            case .person(let person): try repository.setArchived(isArchived, person)
            }
        }
        if !showsArchived { deselectArchived() }
    }

    func delete(_ record: Record) {
        // Let go of it first: a view must not read a deleted model.
        deleting = nil
        switch record {
        case .project(let project):
            if self.project == project { self.project = nil }
            if filter.projectID == project.id { filter.projectID = nil }
            attempt { try repository.delete(project) }
        case .person(let person):
            if self.person == person { self.person = nil }
            if filter.personID == person.id { filter.personID = nil }
            attempt { try repository.delete(person) }
        }
    }

    func delete(_ entry: JournalEntry) {
        deletingEntry = nil
        if self.entry == entry { self.entry = nil }
        opened.removeAll { $0 == entry }
        attempt {
            switch entry {
            case .transfer(let transfer): try repository.delete(transfer)
            case .expense(let expense): try repository.delete(expense)
            }
        }
    }

    private func deselectArchived() {
        if project?.isArchived == true { project = nil }
        if person?.isArchived == true { person = nil }
    }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }
}
