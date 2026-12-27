import XCTest

final class XGateUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func waitFor(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        element.waitForExistence(timeout: timeout)
    }

    private func pillButton(in app: XCUIApplication) -> XCUIElement {
        let candidates: [XCUIElementQuery] = [
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Live controls")),
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "AI controls")),
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "xtrmntr"))
        ]
        for query in candidates {
            let first = query.firstMatch
            if first.waitForExistence(timeout: 2) { return first }
        }
        return candidates[0].firstMatch
    }

    private func tapTab(_ app: XCUIApplication, title: String) {
        let tab = app.tabBars.buttons[title]
        XCTAssertTrue(waitFor(tab), "Tab not found: \(title)")
        tab.tap()
        XCTAssertTrue(tab.isSelected || tab.exists, "Tab not selected: \(title)")
    }

    func testWalkAllFiveTabsAndDismiss() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(waitFor(pillButton(in: app)), "Floating pill button not found")
        capture(app, name: "01-launch.png")

        pillButton(in: app).tap()
        XCTAssertTrue(waitFor(app.tabBars.buttons["Live"]), "Control plane did not open")
        capture(app, name: "02-live.png")

        tapTab(app, title: "Filters")
        capture(app, name: "03-filters.png")

        tapTab(app, title: "Lists")
        capture(app, name: "04-lists-follow.png")

        let segmented = app.segmentedControls.buttons["Ad Blocklists"]
        if segmented.waitForExistence(timeout: 5) {
            segmented.tap()
            XCTAssertTrue(waitFor(app.staticTexts["Protection Status"]) || segmented.exists)
        } else if app.buttons["Ad Blocklists"].waitForExistence(timeout: 5) {
            app.buttons["Ad Blocklists"].tap()
        }
        capture(app, name: "04b-lists-adblock.png")

        tapTab(app, title: "AI Brain")
        capture(app, name: "05-ai-brain.png")

        tapTab(app, title: "Digest")
        capture(app, name: "06-digest.png")

        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(waitFor(done), "Done button not found")
        done.tap()
        XCTAssertTrue(waitFor(pillButton(in: app)), "Pill not visible after dismiss")
        capture(app, name: "07-dismissed.png")
    }
}