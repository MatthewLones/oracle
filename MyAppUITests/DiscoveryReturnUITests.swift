import XCTest

final class DiscoveryReturnUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Reset-enabled fixtures are confined to Simulator; preserve the physical journal.")
        #endif
    }

    func testSwipeDismissReturnsPileAndRevokedCardStaysGoneOnReopen() {
        let app = launch()
        let outgoing = app.buttons["discovery.pile.outgoing"]
        revealControl(outgoing, in: app.scrollViews["discovery.home.scroll"])
        outgoing.tap()
        let close = app.buttons["discovery.drawer.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        let revoke = app.buttons["discovery.revoke.demo-2"]
        let browser = app.scrollViews["discovery.browser"]
        revealControl(revoke, in: browser)
        // Hittable alone accepts an offscreen nested control on compact iOS.
        // Tap the verified visible X, and reject navigation as a false removal.
        revoke.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(waitUntilHittable(close), "Revoking should keep the browser open.")
        XCTAssertTrue(waitUntilMissing(app.buttons["discovery.entry.demo-2"]))
        dismissByDraggingHeader(app, close: close)
        XCTAssertTrue(waitUntilHittable(outgoing))
        attach(app, "Discovery-Returned-Pile")
        outgoing.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["discovery.entry.demo-3"].waitForExistence(timeout: 3))
        for _ in 0..<2 { app.scrollViews["discovery.browser"].swipeUp() }
        XCTAssertFalse(app.buttons["discovery.entry.demo-2"].exists)
        close.tap()
        XCTAssertTrue(waitUntilHittable(outgoing))
        let found = app.buttons["discovery.pile.incoming"]
        revealControl(found, in: app.scrollViews["discovery.home.scroll"])
        found.tap()
        XCTAssertTrue(app.buttons["discovery.entry.demo-5"].waitForExistence(timeout: 5))
    }

    func testCancelledNativeDismissKeepsDirectGiftUsableThenCloseCanReopen() {
        let app = launch(clearReady: false)
        let ready = app.buttons["discovery.pile.ready"]
        ready.tap()
        let close = app.buttons["discovery.drawer.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        let start = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.midX, dy: close.frame.midY))
        let end = start.withOffset(CGVector(dx: 0, dy: 55))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(waitUntilHittable(close))
        let unwrap = app.buttons["discovery.unwrap"]
        XCTAssertTrue(unwrap.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["discovery.entry.demo-0"].exists)
        close.tap()
        XCTAssertTrue(waitUntilHittable(ready))
        ready.tap()
        XCTAssertTrue(unwrap.waitForExistence(timeout: 5), "Opening and cancelling an unopened gift must not consume it.")
        unwrap.tap()
        let profile = app.buttons["discovery.profile.open"]
        XCTAssertTrue(profile.waitForExistence(timeout: 7))
        revealControl(profile, in: app.scrollViews["discovery.card.scroll"])
        profile.tap()
        XCTAssertTrue(app.buttons["profile-book"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(waitUntilHittable(ready))
        XCTAssertEqual(ready.value as? String, "3 people waiting to be opened")
        ready.tap()
        XCTAssertTrue(app.buttons["discovery.profile.message"].waitForExistence(timeout: 5))
        dismissByDraggingHeader(app, close: close)
        XCTAssertTrue(waitUntilHittable(ready))
        XCTAssertEqual(ready.value as? String, "2 people waiting to be opened")
    }

    private func launch(clearReady: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--snapshot", "--light", "--no-demo-events"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.friends"].waitForExistence(timeout: 10))
        app.buttons["tab.friends"].tap()
        app.buttons["friends.page.1"].tap()
        XCTAssertTrue(app.buttons["discovery.pile.ready"].waitForExistence(timeout: 5))
        if clearReady {
            for _ in 0..<8 {
                let ready = app.buttons["discovery.pile.ready"]
                if !ready.exists { break }
                ready.tap()
                let unwrap = app.buttons["discovery.unwrap"]
                if unwrap.waitForExistence(timeout: 1.5) { unwrap.tap() }
                XCTAssertTrue(app.buttons["discovery.profile.message"].waitForExistence(timeout: 7))
                app.buttons["discovery.drawer.close"].tap()
                XCTAssertTrue(app.buttons["discovery.drawer.close"].waitForNonExistence(timeout: 5))
            }
            XCTAssertTrue(app.buttons["discovery.pile.incoming"].waitForExistence(timeout: 5))
        }
        return app
    }

    private func revealControl(_ control: XCUIElement, in browser: XCUIElement) {
        for _ in 0..<10 {
            let viewport = browser.frame.insetBy(dx: 8, dy: 16)
            if control.exists {
                let frame = control.frame
                if frame.width > 0, frame.height > 0, frame.minY.isFinite,
                   viewport.intersection(frame).height >= min(44, frame.height), control.isHittable { return }
                // Measured short pans avoid overshooting an existing button,
                // and leave space around its full 44-point native hit region.
                let movement = max(-viewport.height * 0.4, min(viewport.height * 0.4, viewport.midY - frame.midY))
                let start = browser.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                start.press(forDuration: 0.05,
                            thenDragTo: start.withOffset(CGVector(dx: 0, dy: movement)),
                            withVelocity: .slow, thenHoldForDuration: 0.1)
            } else { browser.swipeUp() }
        }
        let visible = control.exists && browser.frame.insetBy(dx: 8, dy: 16).intersects(control.frame)
        XCTAssertTrue(visible, "Target frame: \(control.frame); viewport: \(browser.frame)")
        if visible { XCTAssertTrue(control.isHittable) }
    }

    private func dismissByDraggingHeader(_ app: XCUIApplication, close: XCUIElement) {
        let start = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.midX, dy: close.frame.midY))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)),
                    withVelocity: .slow, thenHoldForDuration: 0.1)
    }
    private func waitUntilHittable(_ element: XCUIElement) -> Bool {
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: element)], timeout: 5) == .completed
    }
    private func waitUntilMissing(_ element: XCUIElement) -> Bool {
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)], timeout: 5) == .completed
    }
    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
