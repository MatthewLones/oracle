import XCTest

/// Simulator-only fixtures. Never launch this reset-enabled suite on the user's phone.
final class FeedRegressionUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch(_ appearance: String = "--light") throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Reset fixtures are confined to Simulator; preserve the physical journal.")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--snapshot", appearance, "--no-demo-events"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 10))
        return app
        #endif
    }

    func testDiagonalVerticalSwipesAndReversalsNeverChangeTheDate() throws {
        let app = try launch()
        let feed = app.scrollViews["home-feed"]
        let posts = ["tristan-reflection-2026-12-03", "jiv-reflection-2026-12-03", "jiv-reflection-2-2026-12-03", "juan-reflection-2026-12-03"]
        for (index, post) in posts.enumerated() {
            let play = app.descendants(matching: .any)["video.status.\(post)"]
            XCTAssertTrue(play.waitForExistence(timeout: 5)); XCTAssertTrue(play.isHittable)
            XCTAssertEqual(app.buttons["home-date"].label, "Dec 3")
            if index < posts.count - 1 { drag(feed, from: CGVector(dx: 0.5, dy: 0.78), to: CGVector(dx: 0.65, dy: 0.14)) }
        }
        for post in posts.dropLast().reversed() {
            drag(feed, from: CGVector(dx: 0.60, dy: 0.2), to: CGVector(dx: 0.44, dy: 0.84))
            let play = app.descendants(matching: .any)["video.status.\(post)"]
            XCTAssertTrue(play.waitForExistence(timeout: 5)); XCTAssertTrue(play.isHittable)
            XCTAssertEqual(app.buttons["home-date"].label, "Dec 3")
        }
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "Feed-diagonal-reversals"; attachment.lifetime = .keepAlways; add(attachment)
    }

    func testDateSwipeCommitsOnlyOneDayAndStaysWithAuthor() throws {
        let app = try launch("--dark")
        let media = app.descendants(matching: .any)["person-days.tristan-reflection-2026-12-03"]
        XCTAssertTrue(media.waitForExistence(timeout: 5))
        drag(media, from: CGVector(dx: 0.70, dy: 0.35), to: CGVector(dx: 0.57, dy: 0.35), velocity: .slow)
        XCTAssertEqual(app.buttons["home-date"].label, "Dec 3")
        drag(media, from: CGVector(dx: 0.78, dy: 0.35), to: CGVector(dx: 0.18, dy: 0.38))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'home-date' AND label == 'Dec 2'")).firstMatch.waitForExistence(timeout: 4))
        let previous = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'person-days.empty-tristan'")).firstMatch
        XCTAssertTrue(previous.waitForExistence(timeout: 4))
        XCTAssertTrue(waitForSettledAuthor("tristan", in: app), "Wait for the replacement day to settle before checking the author's hit region.")
        drag(previous, from: CGVector(dx: 0.18, dy: 0.35), to: CGVector(dx: 0.82, dy: 0.35))
        XCTAssertTrue(app.descendants(matching: .any)["video.status.tristan-reflection-2026-12-03"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'home-date' AND label == 'Dec 3'")).firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(waitForSettledAuthor("tristan", in: app))
    }

    func testAutoplayScrubTracksFarAboveTrackAndDoesNotPage() throws {
        let app = try launch()
        let id = "tristan-reflection-2026-12-03"
        let play = app.descendants(matching: .any)["video.status.\(id)"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        let playing = NSPredicate(format: "value == 'Playing'")
        expectation(for: playing, evaluatedWith: play); waitForExpectations(timeout: 6)
        let scrub = app.descendants(matching: .any)["video.scrubber.\(id)"]
        XCTAssertTrue(scrub.waitForExistence(timeout: 5))
        let start = scrub.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        let raised = scrub.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: -8))
        start.press(forDuration: 0.1, thenDragTo: raised, withVelocity: .slow, thenHoldForDuration: 1.5)
        XCTAssertTrue(app.buttons["feed-author.tristan"].isHittable)
        XCTAssertEqual(app.buttons["home-date"].label, "Dec 3")
        let resumed = XCTNSPredicateExpectation(predicate: playing, object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [resumed], timeout: 2), .completed)
        XCTAssertFalse(app.descendants(matching: .any)["video.scrub-preview.\(id)"].exists)
        // The progress value after release proves upward travel kept horizontal acquisition.
        XCTAssertNotEqual(scrub.value as? String, "0 percent")
    }

    func testEdgeHoldReturnsToNormalSpeedWithoutPaging() throws {
        let app = try launch()
        let id = "tristan-reflection-2026-12-03"
        let play = app.descendants(matching: .any)["video.status.\(id)"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "value == 'Playing'"), evaluatedWith: play)
        waitForExpectations(timeout: 6)
        let media = app.descendants(matching: .any)["person-days.\(id)"]
        XCTAssertTrue(media.waitForExistence(timeout: 4))
        // Both 28%-wide side zones support a hold well inside the video.
        // The test recording captures 2× during each hold and pause at center.
        for x in [0.2, 0.8, 0.5] {
            media.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.4)).press(forDuration: 1.2)
            XCTAssertEqual(play.value as? String, "Playing")
        }
        XCTAssertTrue(app.buttons["feed-author.tristan"].isHittable)
        XCTAssertEqual(app.buttons["home-date"].label, "Dec 3")
        XCTAssertEqual(play.value as? String, "Playing")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Feed-edge-hold-released-normal-speed"; attachment.lifetime = .keepAlways; add(attachment)
    }

    func testReplyDraftIsCancellableAndSendingKeepsPostContext() throws {
        let app = try launch()
        let id = "tristan-reflection-2026-12-03"
        XCTAssertFalse(app.buttons["post.comments.\(id)"].exists)
        app.buttons["post.reply.\(id)"].tap()
        let reference = app.descendants(matching: .any)["message.draft-reference.\(id)"]
        XCTAssertTrue(reference.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["message.reference.\(id)"].exists)
        app.buttons["message.remove-reference"].tap()
        XCTAssertFalse(reference.exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["post.reply.\(id)"].tap()
        XCTAssertTrue(reference.waitForExistence(timeout: 5))
        let input = app.descendants(matching: .any)["message-input"]
        input.tap(); input.typeText("That part of your reflection made me smile.")
        app.buttons["send-message"].tap()
        XCTAssertTrue(app.staticTexts["That part of your reflection made me smile."].waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["message.reference.\(id)"].exists)
        XCTAssertFalse(reference.exists)
    }

    private func waitForSettledAuthor(_ personID: String, in app: XCUIApplication) -> Bool {
        var previousY: CGFloat?
        var unchangedSince = Date()
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let feed = app.scrollViews["home-feed"]
            guard feed.exists else { return false }
            let viewport = feed.frame
            let authors = app.buttons.matching(identifier: "feed-author." + personID).allElementsBoundByIndex
            guard let author = authors.first(where: { element in
                let frame = element.frame
                return frame.width > 0 && frame.height >= 24 && frame.minY.isFinite
                    && frame.minY >= viewport.minY - 2 && frame.minY <= viewport.minY + 40
                    && frame.maxY <= viewport.maxY
            }) else { previousY = nil; unchangedSince = Date(); return false }
            let y = author.frame.minY
            if previousY == nil || abs(y - previousY!) > 1 {
                previousY = y; unchangedSince = Date(); return false
            }
            return Date().timeIntervalSince(unchangedSince) >= 0.25 && author.isHittable
        }, object: nil)
        return XCTWaiter.wait(for: [settled], timeout: 5) == .completed
    }

    private func drag(_ element: XCUIElement, from: CGVector, to: CGVector, velocity: XCUIGestureVelocity = .fast) {
        element.coordinate(withNormalizedOffset: from).press(forDuration: 0.05,
            thenDragTo: element.coordinate(withNormalizedOffset: to), withVelocity: velocity, thenHoldForDuration: 0.1)
    }
}
