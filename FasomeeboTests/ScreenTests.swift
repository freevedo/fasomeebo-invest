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

    @Test func filterHidesJournalEntriesAndGivesWayToASelectedOne() throws {
        let owner = try state.repository.seedOwner()
        let awa = try state.repository.addPerson(name: "Awa", role: .family)
        let verger = try project("Verger"), other = try project("Autre")
        let transfer = try state.repository.save(TransferFields(
            day: day, sender: owner, recipient: awa, amount: Money(minor: 5, currency: .xof), receivedXOF: 5,
            intendedProject: verger), today: day)
        let expense = try state.repository.save(
            ExpenseFields(day: day, amountXOF: 3, project: verger, payer: awa, category: .labour), today: day)
        func listed() -> [JournalEntry] {
            JournalMonth.months([transfer], [expense], matching: "", filter: state.filter).flatMap(\.entries)
        }
        state.select(.transfer(transfer))
        state.filter.personID = awa.id
        #expect(listed().count == 2 && state.entry == .transfer(transfer))

        // Transfers belong to no project, not even the intended one.
        state.filter.projectID = verger.id
        #expect(listed() == [.expense(expense)] && state.entry == nil)

        state.select(.transfer(transfer))
        #expect(!state.filter.isActive && state.entry == .transfer(transfer))

        state.filter.projectID = other.id
        state.delete(.project(other))
        #expect(!state.filter.isActive)
    }

    @Test func projectColoursFollowTheOrderOfCreation() throws {
        var all = [try project("Aide", investment: false)]
        for index in 0..<6 {
            let added = try project("\(9 - index)")
            added.createdAt = Date(timeIntervalSinceReferenceDate: Double(index))
            all.append(added)
        }
        let slots = ProjectColors(all.reversed()).slots
        #expect(all.map { slots[$0.id] } == [nil, 0, 1, 2, 3, 4, nil])
    }

    @Test func axisLabelsStayShort() {
        let francs = AmountStyle(currency: .xof), euros = AmountStyle(currency: .eur)
        #expect(francs.axis(1_500_000, max: 2_000_000) == "1,5\u{00A0}M\u{00A0}FCFA")
        #expect(francs.axis(0, max: 2_000_000) == "0\u{00A0}FCFA")
        #expect(francs.axis(800_000, max: 800_000) == "800\u{202F}000\u{00A0}FCFA")
        #expect(euros.axis(1_000_000, max: 1_500_000) == "10\u{202F}000\u{00A0}€")
        #expect(euros.text(327_979) == "500,00\u{00A0}€")
    }

    @Test func everySymbolExists() {
        let symbols = Destination.allCases.map(\.symbol) + ProjectKind.allCases.map(\.symbol)
            + ProjectStatus.allCases.map(\.symbol)
            + ["archivebox", "arrow.uturn.backward", "exclamationmark.circle", "lock.fill", "person.crop.circle",
               "chart.bar", "line.3.horizontal.decrease.circle", "line.3.horizontal.decrease.circle.fill"]
        for symbol in symbols {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }
}
