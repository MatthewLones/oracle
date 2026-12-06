import XCTest

final class DiscoveryCirclesUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Reset-enabled fixtures are confined to Simulator; preserve the physical journal.")
        #endif
    }

    func testNewConnectionsReplacePendingPairAndOracleRemainsReachable() {
        let app = launch()
        app.buttons["friends.page.1"].tap()
        let ready = app.buttons["discovery.pile.ready"]
        XCTAssertTrue(ready.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["discovery.pile.incoming"].exists)
        XCTAssertFalse(app.buttons["discovery.pile.outgoing"].exists)
        XCTAssertFalse(app.buttons["discovery.start"].isHittable)
        let home = app.scrollViews["discovery.home.scroll"]
        home.swipeUp()
        XCTAssertTrue(app.buttons["discovery.start"].isHittable)
        XCTAssertFalse(ready.isHittable)
        attach(app, "Discovery-Oracle-Section")
    }

    func testTribeCreationAndAccessibleGroupMembershipPersist() {
        var app = launch()
        let scroll = app.scrollViews["friends.circles"]
        let add = app.buttons["friends.circle.add"]
        reveal(add, in: scroll)
        add.tap()
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.typeText("Weekends")
        app.alerts.buttons["Create group"].tap()
        let friend = app.buttons.matching(identifier: "friends.member.sample-animal-0").firstMatch
        reveal(friend, in: scroll, direction: .down)
        friend.tap()
        XCTAssertTrue(app.buttons["profile.tribes"].waitForExistence(timeout: 5))
        app.buttons["profile.tribes"].tap()
        let group = app.switches["Weekends"]
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        group.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: group)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
        app.buttons["Done"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.terminate()
        app = launch(reset: false)
        let restoredScroll = app.scrollViews["friends.circles"]
        let heading = app.staticTexts["Weekends"]
        reveal(heading, in: restoredScroll)
        let members = app.buttons.matching(identifier: "friends.member.sample-animal-0")
        let moved = members.allElementsBoundByIndex.first { $0.isHittable && $0.frame.midY > heading.frame.midY }
        XCTAssertNotNil(moved, "The group should contain the selected friend after relaunch.")
        moved?.tap()
        XCTAssertTrue(app.buttons["profile.tribes"].waitForExistence(timeout: 5))
        app.buttons["profile.tribes"].tap()
        XCTAssertEqual(app.switches["Weekends"].value as? String, "1")
        attach(app, "Friends-Tribes-Persisted-Group")
    }

    func testOrdinaryVerticalSwipeAcrossPortraitsScrollsList() {
        let app = launch()
        let scroll = app.scrollViews["friends.circles"]
        let portrait = app.buttons["friends.member.sample-animal-3"]
        XCTAssertTrue(portrait.waitForExistence(timeout: 5))
        XCTAssertTrue(reachable(portrait, in: scroll))
        let before = portrait.frame.minY
        let start = portrait.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        // This starts inside a real portrait, with no long press. It must
        // scroll the parent list rather than lift the tile or open a profile.
        start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -185)),
                    withVelocity: .fast, thenHoldForDuration: 0.1)
        let scrolled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            portrait.exists && portrait.frame.minY < before - 80
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [scrolled], timeout: 5), .completed,
                       "A normal swipe over a portrait must scroll. Before: \(before); after: \(portrait.frame); viewport: \(scroll.frame)")
        XCTAssertTrue(scroll.exists)
        XCTAssertFalse(app.buttons["profile-book"].exists)
        attach(app, "Tribes-Ordinary-Portrait-Swipe")
    }

    func testFriendDragBetweenVisibleCircleSections() {
        let app = launch()
        let scroll = app.scrollViews["friends.circles"]
        let friend = app.buttons["friends.member.sample-animal-11"]
        let target = app.staticTexts["Friends"]
        showTogether(friend, target, in: scroll)
        XCTAssertTrue(reachable(friend, in: scroll), "Drag source frame: \(friend.frame); viewport: \(scroll.frame)")
        XCTAssertTrue(reachable(target, in: scroll), "Drop header frame: \(target.frame); viewport: \(scroll.frame)")
        let portrait = friend.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        portrait.press(forDuration: 0.6, thenDragTo: target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                       withVelocity: .slow, thenHoldForDuration: 0.5)
        let movedBelowHeading = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            friend.exists && target.exists && friend.frame.midY > target.frame.midY
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [movedBelowHeading], timeout: 5), .completed)
        app.terminate()
        let restored = launch(reset: false)
        let restoredScroll = restored.scrollViews["friends.circles"]
        let circleTwo = restored.staticTexts["Friends"]
        reveal(circleTwo, in: restoredScroll)
        let moved = restored.buttons["friends.member.sample-animal-11"]
        reveal(moved, in: restoredScroll)
        XCTAssertGreaterThan(moved.frame.midY, circleTwo.frame.midY)
    }

    private func launch(reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--snapshot", "--light", "--no-demo-events"] + (reset ? ["--reset-demo"] : [])
        app.launch()
        XCTAssertTrue(app.buttons["tab.friends"].waitForExistence(timeout: 10))
        app.buttons["tab.friends"].tap()
        app.buttons["tribe.section.tribes"].tap()
        XCTAssertTrue(app.scrollViews["friends.circles"].waitForExistence(timeout: 4))
        return app
    }

    private enum ScrollDirection { case up, down }

    private func reachable(_ element: XCUIElement, in scroll: XCUIElement) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame, viewport = scroll.frame.insetBy(dx: 2, dy: 8)
        guard frame.width > 0, frame.height > 0,
              frame.minX.isFinite, frame.minY.isFinite,
              viewport.intersection(frame).height >= min(frame.height, 44) else { return false }
        return element.isHittable
    }

    private func panGutter(_ scroll: XCUIElement, by distance: CGFloat) {
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5))
        start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)),
                    withVelocity: .fast, thenHoldForDuration: 0.1)
    }

    private func showTogether(_ first: XCUIElement, _ second: XCUIElement, in scroll: XCUIElement) {
        for _ in 0..<18 {
            let viewport = scroll.frame.insetBy(dx: 2, dy: 20)
            if first.exists && second.exists {
                let union = first.frame.union(second.frame)
                if viewport.contains(union), reachable(first, in: scroll), reachable(second, in: scroll) { return }
                let movement = max(-viewport.height * 0.4, min(viewport.height * 0.4, viewport.midY - union.midY))
                panGutter(scroll, by: abs(movement) < 12 ? -24 : movement)
            } else {
                panGutter(scroll, by: -viewport.height * 0.45)
            }
        }
    }

    private func reveal(_ element: XCUIElement, in scroll: XCUIElement, direction: ScrollDirection = .up) {
        for _ in 0..<18 {
            if reachable(element, in: scroll) { return }
            let viewport = scroll.frame.insetBy(dx: 2, dy: 16)
            if element.exists, element.frame.width > 0, element.frame.height > 0 {
                let movement = max(-viewport.height * 0.45, min(viewport.height * 0.45, viewport.midY - element.frame.midY))
                panGutter(scroll, by: abs(movement) < 12 ? (direction == .up ? -24 : 24) : movement)
            } else {
                panGutter(scroll, by: viewport.height * (direction == .up ? -0.45 : 0.45))
            }
        }
        XCTAssertTrue(reachable(element, in: scroll), "Element frame: \(element.frame); viewport: \(scroll.frame)")
    }
    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
