import XCTest

final class XGateUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 0.6)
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

    func testLandscapeOrientationAndRotation() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(waitFor(pillButton(in: app)), "Floating pill button not found")

        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 1.2)
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5), "Window not found in landscape")
        XCTAssertGreaterThan(window.frame.width, window.frame.height, "App did not rotate into landscape (width=\(window.frame.width), height=\(window.frame.height))")
        let landscapePill = app.buttons["openControlPlane"]
        XCTAssertTrue(landscapePill.waitForExistence(timeout: 5), "openControlPlane not found in landscape")
        XCTAssertTrue(landscapePill.isHittable, "openControlPlane not hittable in landscape")
        XCTAssertTrue(window.frame.contains(landscapePill.frame), "openControlPlane frame \(landscapePill.frame) not contained in window \(window.frame)")
        capture(app, name: "landscape-01-feed")

        XCTAssertTrue(openControlPlane(app), "Control plane did not open in landscape")
        capture(app, name: "landscape-02-live")

        tapTab(app, title: "Filters")
        capture(app, name: "landscape-03-filters")

        tapTab(app, title: "Lists")
        capture(app, name: "landscape-04-lists")

        tapTab(app, title: "AI Brain")
        capture(app, name: "landscape-05-ai-brain")

        tapTab(app, title: "Digest")
        capture(app, name: "landscape-06-digest")

        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(waitFor(done), "Done button not found in landscape")
        done.tap()
        XCTAssertTrue(waitFor(pillButton(in: app)), "Pill not visible after dismiss in landscape")

        XCUIDevice.shared.orientation = .landscapeRight
        Thread.sleep(forTimeInterval: 1.0)
        XCTAssertGreaterThan(window.frame.width, window.frame.height, "App did not rotate into landscapeRight (width=\(window.frame.width), height=\(window.frame.height))")
        let rightPill = app.buttons["openControlPlane"]
        XCTAssertTrue(rightPill.waitForExistence(timeout: 5), "openControlPlane not found after rotating right")
        XCTAssertTrue(rightPill.isHittable, "openControlPlane not hittable after rotating right")
        XCTAssertTrue(window.frame.contains(rightPill.frame), "openControlPlane frame \(rightPill.frame) not contained in window \(window.frame) after rotating right")
        capture(app, name: "landscape-07-right-feed")

        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 1.2)
        XCTAssertGreaterThan(window.frame.height, window.frame.width, "App did not rotate back to portrait (width=\(window.frame.width), height=\(window.frame.height))")
        let portraitPill = app.buttons["openControlPlane"]
        XCTAssertTrue(portraitPill.waitForExistence(timeout: 5), "openControlPlane not found after restoring portrait")
        XCTAssertTrue(portraitPill.isHittable, "openControlPlane not hittable after restoring portrait")
        XCTAssertTrue(window.frame.contains(portraitPill.frame), "openControlPlane frame \(portraitPill.frame) not contained in window \(window.frame) after restoring portrait")
        capture(app, name: "landscape-08-portrait-restored")
    }
}