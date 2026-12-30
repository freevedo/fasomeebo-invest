import XCTest

/// Add a transfer, add an expense, and see the balance change.
final class WorkedCaseUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchArguments = ["--in-memory", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
    }

    func testBalanceFollowsTheEntries() {
        openSheet("n", [.command, .option])
        app.typeText("Issa")
        save()

        openSheet("n", [.command, .shift])
        app.typeText("Verger")
        save()

        openSheet("t", .command)
        app.typeText("500000")
        app.sheets.radioButtons["FCFA"].click()
        choose("Issa", from: "Choisir…")
        save()
        showPeople()
        expectAmount("500\u{202F}000")

        openSheet("n", .command)
        app.typeText("350000")
        choose("Verger", from: "Choisir…")
        choose("Issa", from: "Moi")
        save()
        showPeople()
        expectAmount("150\u{202F}000")
    }

    private func openSheet(_ key: String, _ modifiers: XCUIElement.KeyModifierFlags) {
        app.typeKey(key, modifierFlags: modifiers)
        XCTAssert(app.sheets.firstMatch.waitForExistence(timeout: 10), "no sheet for \(key)")
    }

    private func save() {
        app.typeKey(.return, modifierFlags: [])
        XCTAssert(app.sheets.firstMatch.waitForNonExistence(timeout: 10), "the sheet did not close")
    }

    /// Picks an item in the menu that currently shows `current`.
    private func choose(_ item: String, from current: String) {
        app.sheets.popUpButtons.matching(NSPredicate(format: "value == %@", current)).firstMatch.click()
        app.menuItems[item].firstMatch.click()
    }

    /// Issa is still selected there since being created.
    private func showPeople() { app.staticTexts["Personnes"].firstMatch.click() }

    private func expectAmount(_ amount: String) {
        let shown = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", amount, amount)
        XCTAssert(
            app.windows.descendants(matching: .staticText).matching(shown).firstMatch.waitForExistence(timeout: 10),
            "\(amount) is not shown")
    }
}
