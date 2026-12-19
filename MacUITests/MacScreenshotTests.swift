import XCTest

/// Captures Mac App Store screenshots. Run by the Screenshots workflow (MacScreenshots
/// scheme); each window capture is placed on the App Store background and uploaded.
/// Attachment names become file names (and the order on the App Store).
final class MacScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    @MainActor
    func testMacScreenshots() {
        let app = XCUIApplication()
        // Screenshot mode seeds demo data; ignore any restored window state.
        app.launchArguments = ["-screenshots", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        app.activate()

        snap("01-Budget", after: app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Left in' OR label CONTAINS 'Over budget'")).firstMatch, in: app)

        open("Activity", in: app)
        snap("02-Activity", after: app.tables.firstMatch, in: app)

        open("People", in: app)
        snap("03-People", after: app.staticTexts["People"].firstMatch, in: app)

        open("Reports", in: app)
        snap("04-Reports", after: app.staticTexts["Reports"].firstMatch, in: app)

        open("Budget", in: app)
        let add = app.buttons["New Expense"].firstMatch
        if add.waitForExistence(timeout: 5) {
            add.click()
            let amount = app.textFields.firstMatch
            if amount.waitForExistence(timeout: 5) {
                amount.click()
                amount.typeText("42.18")
                let groceries = app.buttons["Groceries"].firstMatch
                if groceries.exists { groceries.click() }
            }
            snap("05-AddExpense", after: app.sheets.firstMatch, in: app)
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.exists { cancel.click() }
        }

        app.terminate()
    }

    // MARK: - Helpers

    /// Clicks a section in the sidebar. SwiftUI's sidebar list is an outline on the Mac.
    @MainActor
    private func open(_ name: String, in app: XCUIApplication) {
        for row in [app.outlines.staticTexts[name].firstMatch,
                    app.tables.staticTexts[name].firstMatch,
                    app.cells.staticTexts[name].firstMatch] {
            if row.waitForExistence(timeout: 2) {
                row.click()
                return
            }
        }
        let text = app.staticTexts[name].firstMatch
        if text.waitForExistence(timeout: 2) { text.click() }
    }

    /// Captures the app's window alone (not the whole desktop) once the screen has loaded.
    @MainActor
    private func snap(_ name: String, after element: XCUIElement, in app: XCUIApplication) {
        _ = element.waitForExistence(timeout: 12)
        sleep(2) // let images and animations settle
        let window = app.windows.firstMatch
        let screenshot = window.exists ? window.screenshot() : XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
