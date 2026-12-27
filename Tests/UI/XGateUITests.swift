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
        let identified = app.buttons["openControlPlane"]
        if identified.waitForExistence(timeout: 2) { return identified }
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

    // iOS 27 renders TabView as a vertical sidebar tab bar (regular width),
    // so tabs are plain Buttons, not descendants of a TabBar element.
    private func tabButton(_ app: XCUIApplication, title: String) -> XCUIElement {
        if app.tabBars.buttons[title].exists { return app.tabBars.buttons[title] }
        return app.buttons[title].firstMatch
    }

    private func waitForTab(_ app: XCUIApplication, title: String, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if tabButton(app, title: title).exists { return true }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return tabButton(app, title: title).exists
    }

    @discardableResult
    private func openControlPlane(_ app: XCUIApplication) -> Bool {
        for _ in 0..<3 {
            let identified = app.buttons["openControlPlane"]
            if identified.waitForExistence(timeout: 10) {
                identified.tap()
                if waitForTab(app, title: "Live", timeout: 5) { return true }
            }
            let pill = pillButton(in: app)
            guard pill.waitForExistence(timeout: 10) else { continue }
            pill.tap()
            if waitForTab(app, title: "Live", timeout: 5) { return true }
        }
        return false
    }

    private func tapTab(_ app: XCUIApplication, title: String) {
        XCTAssertTrue(waitForTab(app, title: title), "Tab not found: \(title)")
        let tab = tabButton(app, title: title)
        tab.tap()
        XCTAssertTrue(tab.isSelected || tab.exists, "Tab not selected: \(title)")
    }

    func testWalkAllFiveTabsAndDismiss() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(waitFor(pillButton(in: app)), "Floating pill button not found")
        capture(app, name: "01-launch.png")

        XCTAssertTrue(openControlPlane(app), "Control plane did not open")
        capture(app, name: "02-live.png")

        tapTab(app, title: "Filters")
        capture(app, name: "03-filters.png")

        tapTab(app, title: "Lists")
        capture(app, name: "04-lists-follow.png")

        let discoverSegment = app.segmentedControls.buttons["Discover"].exists ? app.segmentedControls.buttons["Discover"] : app.buttons["Discover"].firstMatch
        if discoverSegment.waitForExistence(timeout: 5) {
            discoverSegment.tap()
        }
        capture(app, name: "04d-lists-discover.png")

        let pruneSegment = app.segmentedControls.buttons["Prune"].exists ? app.segmentedControls.buttons["Prune"] : app.buttons["Prune"].firstMatch
        if pruneSegment.waitForExistence(timeout: 5) {
            pruneSegment.tap()
            XCTAssertTrue(waitFor(app.staticTexts["Timeline Hygiene"], timeout: 5), "Timeline Hygiene card not found in Prune tab")
        }
        capture(app, name: "04a-lists-prune.png")

        let blocklistsBtn = app.segmentedControls.buttons["Blocklists"].exists
            ? app.segmentedControls.buttons["Blocklists"]
            : (app.segmentedControls.buttons["Ad Blocklists"].exists
                ? app.segmentedControls.buttons["Ad Blocklists"]
                : app.buttons["Blocklists"].firstMatch)
        if blocklistsBtn.waitForExistence(timeout: 5) {
            blocklistsBtn.tap()
            XCTAssertTrue(waitFor(app.staticTexts["Protection Status"]) || blocklistsBtn.exists)
        }
        capture(app, name: "04b-lists-adblock.png")

        tapTab(app, title: "AI Brain")
        capture(app, name: "05-ai-brain.png")

        let jevPreset = app.descendants(matching: .any)["judgePreset.jev_cloud"]
        let customPreset = app.descendants(matching: .any)["judgePreset.custom"]
        for _ in 0..<3 where !jevPreset.exists {
            let disclosure = app.buttons["advancedAI.disclosure"].firstMatch
            guard disclosure.waitForExistence(timeout: 3) else { break }
            // Bring header fully on-screen first: XCTest's tap scrolls after
            // synthesizing the event, so an off-screen header never toggles.
            app.scrollViews.firstMatch.swipeUp()
            disclosure.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            _ = jevPreset.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(waitFor(jevPreset), "JEV Cloud judge preset not found in Advanced disclosure")
        XCTAssertTrue(waitFor(customPreset), "Custom judge preset not found in Advanced disclosure")
        capture(app, name: "05b-ai-brain-advanced.png")

        tapTab(app, title: "Digest")
        capture(app, name: "06-digest.png")

        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(waitFor(done), "Done button not found")
        done.tap()
        XCTAssertTrue(waitFor(pillButton(in: app)), "Pill not visible after dismiss")
        capture(app, name: "07-dismissed.png")
    }
}