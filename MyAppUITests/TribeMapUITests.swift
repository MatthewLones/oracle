import XCTest

final class TribeMapUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(reset: Bool = true) throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Reset-enabled map scenarios are confined to Simulator.")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--snapshot", "--light", "--no-demo-events"] + (reset ? ["--reset-demo"] : [])
        app.launch()
        XCTAssertTrue(app.buttons["tab.friends"].waitForExistence(timeout: 10))
        app.buttons["tab.friends"].tap()
        XCTAssertTrue(app.buttons["map.manual"].waitForExistence(timeout: 10))
        return app
        #endif
    }

    func testMapZoomManualLocationAndProfileRemainUsable() throws {
        let app = try launch()
        let sample = app.staticTexts["map.sample.disclosure"]
        XCTAssertTrue(sample.exists || app.descendants(matching: .any)["map.sample.disclosure"].exists)
        app.buttons["map.zoom.in"].tap()
        app.buttons["map.zoom.out"].tap()
        let scrubber = app.descendants(matching: .any)["map.zoom.scrubber"]
        XCTAssertTrue(scrubber.waitForExistence(timeout: 5))
        let priorZoom = scrubber.value as? String
        let thumb = scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        thumb.press(forDuration: 0.05, thenDragTo: thumb.withOffset(CGVector(dx: 0, dy: -55)),
                    withVelocity: .slow, thenHoldForDuration: 0.15)
        let zoomChanged = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (scrubber.value as? String) != priorZoom
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [zoomChanged], timeout: 5), .completed)
        app.buttons["map.recenter.friends"].tap()
        app.buttons["map.manual"].tap()
        let name = app.textFields["map.manual.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.press(forDuration: 1)
        if app.menuItems["Select All"].waitForExistence(timeout: 1) {
            app.menuItems["Select All"].tap()
            name.typeText("My quiet spot")
        } else {
            let value = name.value as? String ?? ""
            name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count) + "My quiet spot")
        }
        app.buttons["map.manual.save"].tap()
        XCTAssertTrue(app.buttons["map.manual"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["map.recenter.self"].exists)
        app.buttons["map.person.self"].tap()
        XCTAssertTrue(app.buttons["profile-book"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["profile.share"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["map.manual"].waitForExistence(timeout: 5))
        app.terminate()
        let restored = try launch(reset: false)
        XCTAssertTrue(restored.buttons["map.recenter.self"].exists)
        XCTAssertTrue(restored.staticTexts["My quiet spot"].exists)
    }

    func testManualPickerCancelKeepsMapAndOtherSectionsReachable() throws {
        let app = try launch()
        app.buttons["map.manual"].tap()
        XCTAssertTrue(app.buttons["map.manual.save"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["map.manual"].waitForExistence(timeout: 5))
        app.buttons["tribe.section.events"].tap()
        XCTAssertTrue(app.buttons["events.new"].waitForExistence(timeout: 5))
        app.buttons["tribe.section.tribes"].tap()
        XCTAssertTrue(app.buttons["friends.circle.options.circle-1"].waitForExistence(timeout: 5))
        app.buttons["tribe.section.map"].tap()
        XCTAssertTrue(app.buttons["map.manual"].waitForExistence(timeout: 5))
    }

    func testDeniedDeviceLocationStillAllowsManualChoice() throws {
        let app = try launch()
        app.buttons["map.device"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for root in [app, springboard] {
            for title in ["Don't Allow", "Don’t Allow"] {
                let deny = root.alerts.buttons[title]
                if deny.exists { deny.tap() }
            }
        }
        let notice = app.descendants(matching: .any)["map.location.error"]
        guard notice.waitForExistence(timeout: 5) else {
            throw XCTSkip("This Simulator already allows device location; run the denial scenario on a fresh or explicitly denied test device.")
        }
        XCTAssertTrue(notice.label.contains("manually"))
        app.buttons["map.manual"].tap()
        let save = app.buttons["map.manual.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.buttons["map.manual"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["map.recenter.self"].exists)
    }
}
