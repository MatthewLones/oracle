import XCTest

final class TribeProfileUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testBookChapterNavigationAndTimelineOpenActualSources() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("The fixture launch belongs only on the Simulator.")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--snapshot", "--light"]
        app.launch()
        app.buttons["tab.profile"].tap()
        let cover = app.buttons["profile-book"]
        XCTAssertTrue(cover.waitForExistence(timeout: 8))
        XCTAssertEqual(cover.value as? String, "Ready")
        XCTAssertTrue(app.buttons["settings"].exists)
        XCTAssertTrue(app.buttons["profile.share"].exists)
        cover.tap()
        let contents = app.scrollViews["book-transcripts"]
        XCTAssertTrue(contents.waitForExistence(timeout: 5))
        let chapter = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "book.chapter.")).firstMatch
        for _ in 0..<6 where !chapter.isHittable { contents.swipeUp() }
        XCTAssertTrue(chapter.isHittable)
        chapter.tap()
        let reader = app.scrollViews["book.chapter.reader"]
        XCTAssertTrue(reader.waitForExistence(timeout: 5))
        let source = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "book.source.")).firstMatch
        for _ in 0..<6 where !source.isHittable { reader.swipeUp() }
        XCTAssertTrue(source.isHittable)
        source.tap()
        XCTAssertTrue(app.otherElements["book-recording-player"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(reader.waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(contents.waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(cover.waitForExistence(timeout: 5))
        let timeline = app.sliders["profile.timeline.scrubber"]
        let profileScroll = app.scrollViews.firstMatch
        for _ in 0..<6 where !timeline.isHittable { profileScroll.swipeUp() }
        XCTAssertTrue(timeline.isHittable)
        timeline.adjust(toNormalizedSliderPosition: 0.8)
        app.buttons["profile.timeline.source"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.sliders["profile.timeline.scrubber"].exists)
        #endif
    }
}
