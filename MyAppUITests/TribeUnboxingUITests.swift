import XCTest

final class TribeUnboxingUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testReadyTakeoverOpensDirectlyAndAvatarDoesNotConsumeAnotherVisit() throws {
        let app = try launch()
        let invitation = app.buttons["discovery.pile.ready"]
        XCTAssertTrue(invitation.waitForExistence(timeout: 5))
        XCTAssertTrue((invitation.value as? String ?? "").contains("3 people"))
        XCTAssertFalse(app.buttons["discovery.pile.incoming"].exists)
        XCTAssertFalse(app.buttons["discovery.pile.outgoing"].exists)
        invitation.tap()
        let unwrap = app.buttons["discovery.unwrap"]
        XCTAssertTrue(unwrap.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["discovery.entry.demo-0"].exists, "Ready access must skip the old intermediate queue.")
        unwrap.tap()
        let message = app.buttons["discovery.profile.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        app.buttons["profile.avatar.tristan"].tap()
        let photoClose = app.buttons["profile.photo.close"]
        XCTAssertTrue(photoClose.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["profile.photo.viewer.edit"].exists)
        photoClose.tap()
        XCTAssertTrue(message.waitForExistence(timeout: 4))
        app.buttons["discovery.drawer.close"].tap()
        XCTAssertTrue(invitation.waitForExistence(timeout: 5))
        XCTAssertTrue((invitation.value as? String ?? "").contains("3 people"), "Avatar presentation must not count as a second visit.")
        invitation.tap()
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertFalse(unwrap.exists)
        app.buttons["discovery.drawer.close"].tap()
        XCTAssertTrue(invitation.waitForExistence(timeout: 5))
        XCTAssertTrue((invitation.value as? String ?? "").contains("2 people"), "Only the completed second visit consumes the ready offer.")
    }

    func testRevealedProfileNavigationAndNaturalActivityScrollRemainInSameVisit() throws {
        let app = try launch()
        app.buttons["discovery.pile.ready"].tap()
        let unwrap = app.buttons["discovery.unwrap"]
        XCTAssertTrue(unwrap.waitForExistence(timeout: 5))
        unwrap.tap()
        let profile = app.buttons["discovery.profile.open"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        profile.tap()
        XCTAssertTrue(app.buttons["profile-book"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["profile.share"].exists)
        XCTAssertFalse(app.buttons["settings"].exists)
        app.buttons["BackButton"].tap()
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        let scroll = app.scrollViews["discovery.card.scroll"]
        let activity = app.buttons["discovery.activity.chat"]
        for _ in 0..<6 where !activity.isHittable { scroll.swipeUp() }
        XCTAssertTrue(activity.isHittable)
        app.buttons["discovery.drawer.close"].tap()
        let invitation = app.buttons["discovery.pile.ready"]
        XCTAssertTrue(invitation.waitForExistence(timeout: 5))
        XCTAssertTrue((invitation.value as? String ?? "").contains("3 people"), "Profile and activity navigation remain part of one ready visit.")
    }

    func testCancelledUnwrapKeepsOfferWrappedAndPendingPairReturnsAfterConsumption() throws {
        let app = try launch()
        let invitation = app.buttons["discovery.pile.ready"]
        invitation.tap()
        let unwrap = app.buttons["discovery.unwrap"]
        XCTAssertTrue(unwrap.waitForExistence(timeout: 5))
        app.buttons["discovery.drawer.close"].tap()
        XCTAssertTrue(invitation.waitForExistence(timeout: 5))
        invitation.tap()
        XCTAssertTrue(unwrap.waitForExistence(timeout: 5), "Closing before unwrapping must not reveal or consume the person.")
        app.buttons["discovery.drawer.close"].tap()
        for _ in 0..<3 {
            XCTAssertTrue(invitation.waitForExistence(timeout: 5))
            invitation.tap()
            XCTAssertTrue(unwrap.waitForExistence(timeout: 5))
            unwrap.tap()
            XCTAssertTrue(app.buttons["discovery.profile.message"].waitForExistence(timeout: 5))
            app.buttons["discovery.drawer.close"].tap()
            XCTAssertTrue(invitation.waitForExistence(timeout: 5))
            invitation.tap()
            XCTAssertTrue(app.buttons["discovery.profile.message"].waitForExistence(timeout: 5))
            app.buttons["discovery.drawer.close"].tap()
        }
        XCTAssertTrue(app.buttons["discovery.pile.incoming"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["discovery.pile.outgoing"].exists)
        XCTAssertFalse(invitation.exists)
        XCTAssertFalse(app.staticTexts["It's a match!"].exists)
    }

    private func launch() throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Fixture launches belong only on the Simulator.")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--snapshot", "--light"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.friends"].waitForExistence(timeout: 10))
        app.buttons["tab.friends"].tap()
        app.buttons["friends.page.1"].tap()
        XCTAssertTrue(app.buttons["discovery.pile.ready"].waitForExistence(timeout: 5))
        return app
        #endif
    }
}
