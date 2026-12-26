import XCTest

final class FinancePlannerUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-seedDemo"]
        app.launch()
    }

    /// 1. Verify all 4 primary tabs render cleanly with zero crashes.
    func testPrimaryTabNavigation() {
        XCTAssertTrue(app.navigationBars["Overview"].waitForExistence(timeout: 8))

        app.tabBars.buttons["Activity"].tap()
        XCTAssertTrue(app.navigationBars["Activity"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Goals"].tap()
        XCTAssertTrue(app.navigationBars["Goals"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    /// 2. Add a manual transaction and verify it persists into Activity.
    func testAddManualTransactionFlow() {
        XCTAssertTrue(app.navigationBars["Overview"].waitForExistence(timeout: 8))

        // Open manual entry sheet via quick action button (scroll view avoids matching the + toolbar menu).
        app.scrollViews.buttons["Add"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["New transaction"].waitForExistence(timeout: 5))

        let amountField = app.textFields["0"]
        XCTAssertTrue(amountField.waitForExistence(timeout: 3))
        amountField.tap()
        amountField.typeText("350")

        let merchantField = app.textFields["Merchant / payee"]
        merchantField.tap()
        merchantField.typeText("Blue Tokai")

        app.navigationBars["New transaction"].buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Overview"].waitForExistence(timeout: 5))

        // Verify transaction appears in Activity.
        app.tabBars.buttons["Activity"].tap()
        XCTAssertTrue(app.staticTexts["Blue Tokai"].waitForExistence(timeout: 5))
    }

    /// 3. Update & save monthly budget goal without crashing.
    func testGoalsSaveFlow() {
        app.tabBars.buttons["Goals"].tap()
        XCTAssertTrue(app.navigationBars["Goals"].waitForExistence(timeout: 5))

        let saveButton = app.navigationBars["Goals"].buttons["Save"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 3))
        saveButton.tap()

        XCTAssertTrue(app.navigationBars["Goals"].waitForExistence(timeout: 4))
        XCTAssertTrue(saveButton.isHittable)
    }

    /// 4. Scan Bill sheet opens and closes cleanly (camera optional on simulator).
    func testScanBillSheetFlow() {
        XCTAssertTrue(app.navigationBars["Overview"].waitForExistence(timeout: 8))
        app.buttons["Scan bill"].tap()
        XCTAssertTrue(app.navigationBars["Scan a bill"].waitForExistence(timeout: 5))
        app.navigationBars["Scan a bill"].buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Overview"].waitForExistence(timeout: 5))
    }

    /// 5. Batch SMS scanner loads sample messages and enables AI scan button.
    func testScanMessagesBatchFlow() {
        XCTAssertTrue(app.navigationBars["Overview"].waitForExistence(timeout: 8))
        app.buttons["Paste SMS"].tap()
        XCTAssertTrue(app.navigationBars["Scan Messages"].waitForExistence(timeout: 5))

        app.buttons["Sample"].tap()
        let scanButton = app.buttons["Scan with on-device AI"]
        XCTAssertTrue(scanButton.waitForExistence(timeout: 3))
        XCTAssertTrue(scanButton.isEnabled)

        app.navigationBars["Scan Messages"].buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Overview"].waitForExistence(timeout: 5))
    }

    /// 6. Settings: SMS automation guide & background AI battery toggles.
    func testSettingsAndBackgroundScanToggles() {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        // Open & close SMS automation setup guide.
        app.staticTexts["SMS automation setup"].tap()
        XCTAssertTrue(app.navigationBars["SMS automation"].waitForExistence(timeout: 5))
        app.navigationBars["SMS automation"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        // Toggle Background AI scan switch.
        let bgToggle = app.switches["Background AI scan"]
        if bgToggle.waitForExistence(timeout: 3) {
            bgToggle.tap()
            bgToggle.tap()
        }
    }
}
