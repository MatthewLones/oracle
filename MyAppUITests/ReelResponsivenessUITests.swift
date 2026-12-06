import XCTest

final class ReelResponsivenessUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch() throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Fixture resets are confined to Simulator.")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--snapshot", "--light", "--no-demo-events"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 10))
        return app
        #endif
    }

    func testAdjacentReelsAreDisplayReadyWhenPagingForwardAndBackWithoutPlayOrLikeControls() throws {
        let app = try launch()
        let ids = ["tristan-reflection-2026-12-03", "jiv-reflection-2026-12-03", "jiv-reflection-2-2026-12-03", "juan-reflection-2026-12-03"]
        let feed = app.scrollViews["home-feed"]
        for (index, id) in ids.enumerated() {
            let status = app.descendants(matching: .any)["video.status.\(id)"]
            XCTAssertTrue(status.waitForExistence(timeout: 4))
            let display = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Playing'"), object: status)
            XCTAssertEqual(XCTWaiter.wait(for: [display], timeout: index == 0 ? 6 : 2), .completed,
                           "A focused warm reel must deliver a display-ready frame promptly.")
            XCTAssertFalse(app.buttons["video.play.\(id)"].exists)
            XCTAssertFalse(app.buttons["post.like.\(id)"].exists)
            if index < ids.count - 1 { feed.swipeUp(velocity: .fast) }
        }
        for id in ids.dropLast().reversed() {
            feed.swipeDown(velocity: .fast)
            let status = app.descendants(matching: .any)["video.status.\(id)"]
            let display = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Playing'"), object: status)
            XCTAssertEqual(XCTWaiter.wait(for: [display], timeout: 2), .completed)
            XCTAssertEqual(app.buttons["home-date"].label, "Dec 3")
        }
    }

    func testWideSideHoldsAndCenterHoldReleaseWithoutChangingPostOrDay() throws {
        let app = try launch(), id = "tristan-reflection-2026-12-03"
        let status = app.descendants(matching: .any)["video.status.\(id)"]
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Playing'"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 6), .completed)
        let media = app.descendants(matching: .any)["person-days.\(id)"]
        for x in [0.2, 0.8, 0.5] {
            media.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.4)).press(forDuration: 1.4)
            XCTAssertEqual(status.value as? String, "Playing")
            XCTAssertTrue(app.buttons["feed-author.tristan"].isHittable)
            XCTAssertEqual(app.buttons["home-date"].label, "Dec 3")
        }
        // XCTest's recording preserves the actual held states for visual review;
        // the unit regression separately checks AVPlayer rate while each is held.
    }
}
