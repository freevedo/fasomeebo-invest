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

    var id: Self { self }
}

/// What the window shows, and the actions shared by its toolbar, menus and lists.
@MainActor @Observable
final class AppState {
    let container: ModelContainer
    let repository: Repository

    var destination: Destination? = .projects
    var project: Project?
    var person: Person?
    var sheet: Sheet?
    /// The record whose deletion was asked for, until the alert is answered.
    var deleting: Record?
    var failure: String?
    var showsArchived = false {
        didSet { if !showsArchived { deselectArchived() } }
    }

    init(_ container: ModelContainer) throws {
        self.container = container
        repository = Repository(container)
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
        // Deselected first: a view must not read a deleted model.
        switch record {
        case .project(let project):
            if self.project == project { self.project = nil }
            attempt { try repository.delete(project) }
        case .person(let person):
            if self.person == person { self.person = nil }
            attempt { try repository.delete(person) }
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
