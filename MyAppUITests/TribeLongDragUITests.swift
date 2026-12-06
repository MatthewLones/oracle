import XCTest

final class TribeLongDragUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        executionTimeAllowance = 180
        #if !targetEnvironment(simulator)
        throw XCTSkip("Reset-enabled long-drag fixtures are confined to Simulator; preserve the physical journal.")
        #endif
    }

    func testBottomEdgeDwellMovesDistantPortraitAndOutsideReleaseKeepsMembership() {
        var app = launch(reset: true)
        var list = app.scrollViews["friends.circles"]
        let source = app.buttons["friends.member.sample-animal-0"]
        reveal(source, in: list, app: app)
        let targetHeading = app.staticTexts["Friends"]
        XCTAssertFalse(isVisible(targetHeading, in: list, app: app),
                       "This regression needs a destination below the initial viewport, not an adjacent visible drop.")
        let viewport = usableViewport(list, app: app)
        let sourceFrame = source.frame
        XCTAssertTrue(viewport.contains(sourceFrame), "The full source portrait must start inside the visible list.")
        let start = source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        let edge = list.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: viewport.midX - list.frame.minX,
            dy: viewport.maxY - 20 - list.frame.minY))

        // The finger travels DOWN from the first row and then stays still near
        // the bottom edge. A normal pan cannot reveal lower content this way.
        // Only edge auto-scroll can bring Friends under this held portrait.
        // Starting in the first row also forces the source out of the viewport
        // during the gesture, covering lazy-grid recognizer lifetime.
        start.press(forDuration: 0.65, thenDragTo: edge, withVelocity: .slow, thenHoldForDuration: 1.1)
        XCTAssertFalse(app.buttons["profile-book"].exists, "A held drag must not activate the portrait's profile link.")
        assertMovedIntoFriends(app)
        attach(app, "Tribes-Long-Drag-Auto-Scroll-Destination")

        app.terminate()
        app = launch(reset: false)
        assertMovedIntoFriends(app)
        list = app.scrollViews["friends.circles"]

        // Public XCTest touch synthesis cannot navigate with a second finger
        // during an acquired drag. Exercise a real cancellation route instead:
        // release outside every section, then navigate away and return.
        let moved = app.buttons["friends.member.sample-animal-0"]
        let outside = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: app.frame.minX + 2,
            dy: usableViewport(list, app: app).minY - 16))
        moved.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
            .press(forDuration: 0.65, thenDragTo: outside, withVelocity: .slow, thenHoldForDuration: 0.1)
        app.buttons["tribe.section.map"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["friends.map"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["tribe.section.tribes"].tap()
        XCTAssertTrue(app.scrollViews["friends.circles"].waitForExistence(timeout: 5))
        assertMovedIntoFriends(app)

        app.terminate()
        app = launch(reset: false)
        assertMovedIntoFriends(app)
        attach(app, "Tribes-Outside-Release-Preserves-Membership")
    }

    private func launch(reset: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--snapshot", "--light", "--no-demo-events"] + (reset ? ["--reset-demo"] : [])
        app.launch()
        XCTAssertTrue(app.buttons["tab.friends"].waitForExistence(timeout: 10))
        app.buttons["tab.friends"].tap()
        XCTAssertTrue(app.buttons["tribe.section.tribes"].waitForExistence(timeout: 5))
        app.buttons["tribe.section.tribes"].tap()
        XCTAssertTrue(app.scrollViews["friends.circles"].waitForExistence(timeout: 5))
        return app
    }

    private func assertMovedIntoFriends(_ app: XCUIApplication,
                                        file: StaticString = #filePath, line: UInt = #line) {
        let list = app.scrollViews["friends.circles"]
        // The stable seed has Justin and Sophie in Friends' final row. Moving
        // animal-0 into that main level appends it as the third portrait there.
        // Same-row geometry proves actual destination membership, unlike a
        // comparison with a header that may be outside a lazy viewport.
        let sophie = app.buttons["friends.member.sophie"]
        reveal(sophie, in: list, app: app, file: file, line: line)
        let moved = app.buttons["friends.member.sample-animal-0"]
        let joinedRow = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard self.isVisible(sophie, in: list, app: app), self.isVisible(moved, in: list, app: app) else { return false }
            return abs(moved.frame.midY - sophie.frame.midY) <= 5
                && moved.frame.minX > sophie.frame.minX + 12
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [joinedRow], timeout: 5), .completed,
                       "The portrait must join Friends' final row and retain that membership. Moved: \(moved.exists ? moved.frame : .zero); Sophie: \(sophie.exists ? sophie.frame : .zero)",
                       file: file, line: line)
    }

    private func usableViewport(_ list: XCUIElement, app: XCUIApplication) -> CGRect {
        var frame = list.frame.intersection(app.frame)
        let topControl = app.buttons["tribe.section.tribes"]
        if topControl.exists, topControl.frame.maxY > frame.minY, topControl.frame.maxY < frame.maxY {
            frame = CGRect(x: frame.minX, y: topControl.frame.maxY,
                           width: frame.width, height: frame.maxY - topControl.frame.maxY)
        }
        let bottomControl = app.buttons["tab.friends"]
        if bottomControl.exists, bottomControl.frame.minY < frame.maxY, bottomControl.frame.minY > frame.minY {
            frame.size.height = bottomControl.frame.minY - frame.minY
        }
        return frame.insetBy(dx: 4, dy: 8)
    }

    private func isVisible(_ element: XCUIElement, in list: XCUIElement, app: XCUIApplication) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame, viewport = usableViewport(list, app: app)
        guard frame.width > 0, frame.height > 0, frame.minY.isFinite, frame.maxY.isFinite,
              !viewport.isNull, !frame.intersection(viewport).isNull,
              frame.intersection(viewport).height >= min(frame.height - 1, viewport.height * 0.9),
              frame.midY >= viewport.minY, frame.midY <= viewport.maxY else { return false }
        return element.isHittable
    }

    private func reveal(_ element: XCUIElement, in list: XCUIElement, app: XCUIApplication,
                        file: StaticString = #filePath, line: UInt = #line) {
        for attempt in 0..<14 {
            if isVisible(element, in: list, app: app) { return }
            let viewport = usableViewport(list, app: app)
            guard viewport.width > 20, viewport.height > 80 else { break }
            var movement = viewport.height * (attempt < 9 ? -0.4 : 0.4)
            if element.exists {
                let frame = element.frame
                if frame.height > 0, frame.minY.isFinite, frame.midY.isFinite {
                    movement = max(-viewport.height * 0.4, min(viewport.height * 0.4, viewport.midY - frame.midY))
                    if abs(movement) < 12 { movement = -24 }
                }
            }
            let y = movement < 0 ? viewport.maxY - viewport.height * 0.2 : viewport.minY + viewport.height * 0.2
            let start = list.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
                dx: viewport.maxX - 5 - list.frame.minX, dy: y - list.frame.minY))
            start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: movement)),
                        withVelocity: .fast, thenHoldForDuration: 0.1)
        }
        XCTFail("Could not reveal the portrait within bounded scrolls. Target: \(element.exists ? element.frame : .zero); viewport: \(usableViewport(list, app: app))",
                file: file, line: line)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
