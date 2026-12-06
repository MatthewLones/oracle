import XCTest

final class TribePhaseUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch(_ extra: [String] = []) throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Fixture launches are confined to Simulator.")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--light"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["home.questions"].waitForExistence(timeout: 10))
        return app
        #endif
    }

    func testReflectionOnlyUnlocksAfterExplicitPrivateCommit() throws {
        let app = try launch(["--capture-fixture-video"])
        let gate = app.descendants(matching: .any)["daily-reflection.gate"].firstMatch
        XCTAssertTrue(gate.waitForExistence(timeout: 5))
        app.buttons["daily-reflection.begin"].tap()
        let ready = app.buttons["save-camera-capture"]
        XCTAssertTrue(ready.waitForExistence(timeout: 15))
        ready.tap()
        let publish = app.buttons["composer.publish"]
        XCTAssertTrue(publish.waitForExistence(timeout: 5))
        let main = app.switches["composer.main.enabled"]
        XCTAssertTrue(main.waitForExistence(timeout: 5))
        main.tap()
        XCTAssertEqual(publish.label, "Save privately")
        publish.tap()
        XCTAssertTrue(gate.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["event.feed.open.tribe-event-demo-lakeside"].waitForExistence(timeout: 8))
        app.terminate()
        app.launchArguments = ["--light"]
        app.launch()
        XCTAssertTrue(gate.waitForNonExistence(timeout: 8))
    }

    func testSummaryCitationKeepsFeedAndDrawerUsable() throws {
        let app = try launch(["--snapshot", "--no-demo-events"])
        let expand = app.buttons["summary.expand.tristan-reflection-2026-12-03"]
        XCTAssertTrue(expand.waitForExistence(timeout: 15))
        expand.tap()
        let citation = app.buttons["summary.citation.tristan-reflection-2026-12-03-highlight-0"]
        XCTAssertTrue(citation.waitForExistence(timeout: 5))
        citation.tap()
        XCTAssertTrue(app.scrollViews["home-feed"].exists)
        XCTAssertTrue(app.buttons["summary.collapse.tristan-reflection-2026-12-03"].exists)
        app.buttons["summary.collapse.tristan-reflection-2026-12-03"].tap()
        let drawer = app.descendants(matching: .any)["summary.drawer.tristan-reflection-2026-12-03"].firstMatch
        let collapsed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in drawer.exists && drawer.frame.height < 55 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [collapsed], timeout: 4), .completed)
        XCTAssertTrue(expand.isHittable)
        expand.tap()
        XCTAssertTrue(citation.waitForExistence(timeout: 5))
    }

    func testEventsAttendanceCalendarCancelAndTribeManagementAreReachable() throws {
        let app = try launch()
        app.buttons["tab.friends"].tap()
        XCTAssertTrue(app.buttons["tribe.section.events"].waitForExistence(timeout: 8))
        app.buttons["tribe.section.events"].tap()
        let event = app.buttons["events.open.tribe-event-demo-lakeside"]
        XCTAssertTrue(event.waitForExistence(timeout: 8))
        event.tap()
        let going = app.buttons["event.rsvp.going"]
        XCTAssertTrue(going.waitForExistence(timeout: 8))
        going.tap()
        XCTAssertTrue(app.buttons["event.rsvp.clear"].waitForExistence(timeout: 5))
        let calendar = app.buttons["event.calendar"]
        if !calendar.isHittable { app.scrollViews.firstMatch.swipeUp() }
        calendar.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 8))
        cancel.tap()
        let discard = app.buttons["Discard Changes"]
        if discard.waitForExistence(timeout: 2) { discard.tap() }
        XCTAssertTrue(app.buttons["event.calendar"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["event.rsvp.clear"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["tribe.section.tribes"].tap()
        let options = app.buttons["friends.circle.options.circle-1"]
        XCTAssertTrue(options.waitForExistence(timeout: 8))
        options.tap()
        XCTAssertTrue(app.buttons["Rename"].waitForExistence(timeout: 5))
    }

    func testOracleKeepsOneDrawerFromCompositionThroughResults() throws {
        let app = try launch()
        app.buttons["tab.friends"].tap()
        app.buttons["friends.page.1"].tap()
        let start = app.buttons["discovery.start"]
        let overview = app.scrollViews["discovery.home.scroll"]
        XCTAssertTrue(overview.waitForExistence(timeout: 8))
        for _ in 0..<3 where !start.isHittable { overview.swipeUp() }
        XCTAssertTrue(start.isHittable)
        start.tap()
        let prompt = app.textFields["discovery.prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 8))
        prompt.tap(); prompt.typeText("People who like reading and walks")
        app.buttons["oracle.review"].tap()
        XCTAssertTrue(app.buttons["oracle.submit"].waitForExistence(timeout: 5))
        app.buttons["oracle.submit"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["oracle.results"].firstMatch.waitForExistence(timeout: 12))
        XCTAssertEqual(app.navigationBars.matching(identifier: "Oracle").count, 1)
        app.buttons["discovery.drawer.close"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }
}
