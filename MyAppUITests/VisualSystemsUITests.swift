import XCTest

final class VisualSystemsUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch() throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Fixture scenarios are Simulator-only.")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--snapshot", "--light", "--no-demo-events"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.friends"].waitForExistence(timeout: 12))
        return app
        #endif
    }
    func testMapLoadsClustersSelectsAndRemembersCameraAcrossSections() throws {
        let app = try launch()
        app.buttons["tab.friends"].tap()
        let filter = app.buttons["map.filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 10))
        let map = app.descendants(matching: .any).matching(identifier: "friends.map").firstMatch
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.descendants(matching: .any).matching(NSPredicate(format: "value == 'Map loaded'")).count > 0
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 40), .completed)
        attach(app, "Tribe-Soft-Atlas")
        let zoom = app.descendants(matching: .any)["map.zoom.scrubber"]
        app.buttons["map.zoom.in"].tap()
        let zoomed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in (zoom.value as? String) != "13.0" }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [zoomed], timeout: 5), .completed)
        let previous = zoom.value as? String
        app.buttons["tribe.section.events"].tap()
        app.buttons["tribe.section.map"].tap()
        XCTAssertTrue(filter.waitForExistence(timeout: 6))
        XCTAssertEqual(zoom.value as? String, previous)
        let portraits = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'map.person.'"))
        let pin = portraits.firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 8))
        pin.tap()
        XCTAssertTrue(app.buttons["map.open.profile"].waitForExistence(timeout: 4))
        attach(app, "Tribe-Map-Friend-Card")
        app.buttons["map.open.profile"].tap()
        XCTAssertTrue(app.buttons["profile-book"].waitForExistence(timeout: 20))
        XCTAssertTrue(map.exists || app.buttons["profile-book"].exists)
    }
    func testCrystalDropSnapsActivatesEntersAndReturns() throws {
        let app = try launch()
        app.buttons["tab.friends"].tap()
        app.buttons["friends.page.1"].tap()
        let scroll = app.scrollViews["discovery.home.scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        scroll.swipeUp()
        let start = app.buttons["discovery.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        let active = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Thinking'"), object: start)
        XCTAssertEqual(XCTWaiter.wait(for: [active], timeout: 5), .completed)
        attach(app, "Crystal-Drop-Active")
        start.tap()
        XCTAssertTrue(app.buttons["discovery.drawer.close"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.textFields["discovery.prompt"].exists || app.textViews["discovery.prompt"].exists)
        attach(app, "Crystal-Drop-Oracle")
        app.buttons["discovery.drawer.close"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertEqual(start.value as? String, "Thinking")
        start.tap()
        XCTAssertTrue(app.buttons["discovery.drawer.close"].waitForExistence(timeout: 8))
    }
    func testBookOrbitsOpensAndClosesBackToTheSameCover() throws {
        let app = try launch()
        app.buttons["tab.profile"].tap()
        let book = app.buttons["profile-book"]
        XCTAssertTrue(book.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Ready'"), object: book)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 45), .completed)
        attach(app, "Book-V2-Matte-Leather")
        let center = book.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: 80, dy: -25)))
        attach(app, "Book-V2-Orbited")
        book.tap()
        let close = app.buttons["book.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        XCTAssertTrue(app.scrollViews["book-transcripts"].waitForExistence(timeout: 8))
        attach(app, "Book-V2-Native-Reader")
        close.tap()
        XCTAssertTrue(book.waitForExistence(timeout: 10))
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Ready'"), object: book)
        XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 15), .completed)
        attach(app, "Book-V2-Returned")
    }
    func testLibraryPromotesOneBookAndCancelledCloseReturnsToReader() throws {
        let app = try launch()
        app.buttons["tab.friends"].tap()
        app.buttons["tribe.section.tribes"].tap()
        XCTAssertTrue(app.buttons["books.open"].waitForExistence(timeout: 6))
        app.buttons["books.open"].tap()
        let entry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'books.person.'")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        attach(app, "Book-V2-Library")
        entry.tap()
        let book = app.buttons["profile-book"]
        XCTAssertTrue(book.waitForExistence(timeout: 12))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Ready'"), object: book)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 40), .completed)
        book.tap()
        let close = app.buttons["book.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.11, dy: 0.4)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        let returnedToReader = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: book)
        XCTAssertEqual(XCTWaiter.wait(for: [returnedToReader], timeout: 8), .completed)
        attach(app, "Book-V2-Cancelled-Close")
        close.tap()
        XCTAssertTrue(book.waitForExistence(timeout: 10))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }
}
