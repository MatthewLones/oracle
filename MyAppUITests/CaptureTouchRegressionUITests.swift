import XCTest

/// These drive real UIKit touch delivery. Harness cases verify component gesture
/// ownership on Simulator; hardware cases run only when explicitly requested.
final class CaptureTouchRegressionUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func harness() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--light", "--capture-touch-harness"]
        app.launch()
        app.buttons["tab.capture"].tap()
        XCTAssertTrue(app.buttons["touch-harness-shutter"].waitForExistence(timeout: 5))
        return app
    }

    func testHeldShutterTracksFarAboveItsBoundsWithoutSheetOrModeTakingOver() {
        let app = harness()
        let shutter = app.buttons["touch-harness-shutter"]
        let start = shutter.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 32, dy: -260))
        start.press(forDuration: 0.3, thenDragTo: end)
        XCTAssertEqual(app.staticTexts["capture-touch-events"].label, "1,1,0,0,0")
        XCTAssertGreaterThan(Double(app.staticTexts["capture-touch-travel"].label) ?? 0, 200)
        XCTAssertTrue(shutter.isHittable)
        app.buttons["Close touch harness"].tap()
    }

    func testHeldRightDragKeepsOwnershipAndTapRemainsSeparate() {
        let app = harness()
        let shutter = app.buttons["touch-harness-shutter"]
        shutter.tap()
        let start = shutter.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.3, thenDragTo: start.withOffset(CGVector(dx: 110, dy: -20)))
        XCTAssertEqual(app.staticTexts["capture-touch-events"].label, "1,1,0,1,0")
        app.buttons["Close touch harness"].tap()
    }

    func testPreviewPinchChangesZoomWithoutChangingMode() {
        let app = harness()
        let preview = app.otherElements["touch-harness-pinch"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        preview.pinch(withScale: 2, velocity: 1)
        XCTAssertGreaterThan(Double(app.staticTexts["capture-touch-zoom"].label) ?? 0, 1.2)
        let before = Double(app.staticTexts["capture-touch-zoom"].label) ?? 1
        preview.pinch(withScale: 0.6, velocity: -1)
        XCTAssertLessThan(Double(app.staticTexts["capture-touch-zoom"].label) ?? 6, before)
        XCTAssertEqual(app.staticTexts["capture-touch-events"].label, "0,0,0,0,0")
        app.buttons["Close touch harness"].tap()
    }

    func testPhysicalPhotoQuickTakeLocksAndStopsThroughNormalUI() throws {
        guard ProcessInfo.processInfo.environment["RETRO_RUN_PHYSICAL_TOUCH_TESTS"] == "1" else {
            throw XCTSkip("Requires an explicitly authorized, signed physical UI-test runner and camera permission.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--light"] // Never reset a physical journal.
        app.launch()
        app.buttons["tab.capture"].tap()
        app.buttons["capture-mode.photo"].tap()
        let shutter = app.buttons["camera-shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: shutter)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        let start = shutter.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.7, thenDragTo: start.withOffset(CGVector(dx: 95, dy: -15)))
        XCTAssertTrue(app.otherElements["camera-recording-state"].waitForExistence(timeout: 5)
                      || app.staticTexts["camera-recording-state"].exists)
        XCTAssertEqual(shutter.label, "Stop video")
        XCTAssertTrue(app.buttons["capture-mode.photo"].isSelected)
        shutter.tap()
        XCTAssertTrue(app.buttons["save-camera-capture"].waitForExistence(timeout: 12))
        app.buttons["close-capture"].tap() // Retake removes the temporary movie.
        XCTAssertTrue(shutter.waitForExistence(timeout: 5))
        app.buttons["close-capture"].tap()
    }
}
