import AppKit
import SwiftData
import Testing
@testable import Fasomeebo

@MainActor
struct ScreenTests {
    private let state: AppState
    private let day = Day(rawValue: 20270110)!

    init() throws { state = try AppState(Store.inMemory()) }

    @discardableResult
    private func project(_ name: String, investment: Bool = true) throws -> Project {
        try state.repository.addProject(name: name, kind: .land, startDay: day, isInvestment: investment)
    }

    @Test func projectsAreSortedByNameWithFamilySupportAndArchivesApart() throws {
        let old = try project("Ancien")
        let all = [try project("verger"), try project("Épargne"), try project("Aide", investment: false), old]
        state.setArchived(true, .project(old))

        let sections = ProjectSections(all)
        #expect(sections.investments.map(\.name) == ["Épargne", "verger"])
        #expect(sections.familySupport.map(\.name) == ["Aide"])
        #expect(sections.archived.map(\.name) == ["Ancien"])
    }

    @Test func ownerIsListedFirst() throws {
        let awa = try state.repository.addPerson(name: "Awa", role: .family)
        let owner = try state.repository.seedOwner()
        #expect(PeopleSections([awa, owner]).current.map(\.id) == [owner.id, awa.id])
    }

    @Test func archivedRecordIsDeselectedUnlessArchivesAreShown() throws {
        let project = try project("Verger")
        state.select(.project(project))
        state.setArchived(true, .project(project))
        #expect(state.project == nil)

        state.showsArchived = true
        state.select(.project(project))
        state.setArchived(false, .project(project))
        state.setArchived(true, .project(project))
        #expect(state.project == project)

        state.showsArchived = false
        #expect(state.project == nil)
    }

    @Test func deletingDeselectsAndRemoves() throws {
        let awa = try state.repository.addPerson(name: "Awa", role: .family)
        state.select(.person(awa))
        state.delete(.person(awa))
        #expect(state.person == nil)
        #expect(state.failure == nil)
        #expect(try state.container.mainContext.fetchCount(FetchDescriptor<Person>()) == 1)
    }

    @Test func refusedDeletionIsReported() throws {
        state.delete(.person(try state.repository.seedOwner()))
        #expect(state.failure != nil)
    }

    @Test func intendedTransferCountsAsAnEntryOfTheProject() throws {
        let project = try project("Verger")
        let awa = try state.repository.addPerson(name: "Awa", role: .family)
        #expect(!project.hasEntries && !awa.hasEntries)
        try state.repository.save(TransferFields(
            day: day, sender: state.repository.seedOwner(), recipient: awa, amount: Money(minor: 1, currency: .xof),
            receivedXOF: 1, intendedProject: project), today: day)
        #expect(project.hasEntries && awa.hasEntries)
    }

    @Test func blankOptionalTextIsStoredAsNil() throws {
        let awa = try state.repository.addPerson(name: "Awa", role: .family, phone: "  ", note: " Suit le verger ")
        #expect(awa.phone == nil)
        #expect(awa.note == "Suit le verger")
    }

    @Test func pickedDateGivesBackTheSameDay() {
        #expect(Day(day.date) == day)
    }

    @Test func everySymbolExists() {
        let symbols = Destination.allCases.map(\.symbol) + ProjectKind.allCases.map(\.symbol)
            + ProjectStatus.allCases.map(\.symbol)
            + ["archivebox", "arrow.uturn.backward", "exclamationmark.circle", "lock.fill", "person.crop.circle"]
        for symbol in symbols {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }
}
