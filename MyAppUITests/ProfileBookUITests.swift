import XCTest

final class ProfileBookUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testBookOpensScrollsAndRecordingReturnsToTheSamePage() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Reset-enabled book checks are confined to Simulator.")
        #endif
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--snapshot", "--light"]
        app.launch()
        app.buttons["tab.profile"].tap()
        XCTAssertFalse(app.buttons["Recaps"].exists)
        let book = app.buttons["profile-book"]
        XCTAssertTrue(book.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Ready'"), object: book)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 45), .completed, "The cartoon cover must be ready to open.")
        attach(app, "Profile-Book-Cover")
        book.tap()
        let transcript = app.scrollViews["book-transcripts"]
        XCTAssertTrue(transcript.waitForExistence(timeout: 45))
        let recording = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "book-recording.")).firstMatch
        for _ in 0..<8 {
            if recording.exists && recording.frame.minY > transcript.frame.minY + 20 && recording.frame.maxY < transcript.frame.maxY - 20 { break }
            transcript.swipeUp()
        }
        XCTAssertTrue(recording.waitForExistence(timeout: 5))
        attach(app, "Profile-Book-Paper")
        recording.tap()
        XCTAssertTrue(app.otherElements["book-recording-player"].waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)))
        XCTAssertTrue(transcript.waitForExistence(timeout: 5))
        transcript.swipeUp()
        attach(app, "Profile-Book-Scrolled")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.4)))
        XCTAssertTrue(book.waitForExistence(timeout: 5))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }
}
