import XCTest

final class QuestionMasterUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(fixture: Bool = false) throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Question fixture/reset launches are confined to Simulator.")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--light"]
        if fixture { app.launchArguments.append("--capture-fixture-video") }
        app.launch()
        XCTAssertTrue(app.buttons["home.questions"].waitForExistence(timeout: 10))
        return app
        #endif
    }

    func testQuestionsRemainReachableBehindDailyGateAndCategoriesFilterCards() throws {
        let app = try launch()
        XCTAssertTrue(app.buttons["daily-reflection.begin"].waitForExistence(timeout: 5))
        app.buttons["home.questions"].tap()
        XCTAssertTrue(app.buttons["questions.close"].waitForExistence(timeout: 5))
        let first = app.buttons["questions.card.small-moment"]
        for _ in 0..<3 where !first.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(first.exists)
        app.buttons["questions.category.People"].tap()
        XCTAssertFalse(app.buttons["questions.card.small-moment"].exists)
        XCTAssertTrue(app.buttons["questions.card.learned-from-someone"].exists)
        let scroll = app.scrollViews.firstMatch
        let note = app.staticTexts["questions.design-note"]
        for _ in 0..<7 where !note.isHittable { scroll.swipeUp() }
        XCTAssertTrue(note.isHittable)
        app.buttons["questions.close"].tap()
        XCTAssertTrue(app.buttons["home.questions"].isHittable)
    }

    func testVideoAnswerUsesPrivateComposerAndSurvivesRelaunch() throws {
        let app = try launch(fixture: true)
        app.buttons["home.questions"].tap()
        let first = app.buttons["questions.card.small-moment"]
        for _ in 0..<3 where !first.isHittable { app.scrollViews.firstMatch.swipeUp() }
        let debug = XCTAttachment(string: app.debugDescription); debug.lifetime = .keepAlways; add(debug)
        first.tap()
        XCTAssertTrue(app.descendants(matching: .any)["questions.capture.prompt"].waitForExistence(timeout: 5))
        let review = app.buttons["save-camera-capture"]
        XCTAssertTrue(review.waitForExistence(timeout: 15))
        review.tap()
        let commit = app.buttons["composer.publish"]
        XCTAssertTrue(commit.waitForExistence(timeout: 5))
        XCTAssertEqual(commit.label, "Save privately")
        XCTAssertEqual(app.switches["composer.main.enabled"].value as? String, "0")
        XCTAssertTrue(app.buttons["composer.purpose.note"].isSelected)
        commit.tap()
        let answered = app.staticTexts["questions.answered-count"]
        XCTAssertTrue(answered.waitForExistence(timeout: 8))
        XCTAssertEqual(answered.label, "1 question answered")
        XCTAssertFalse(app.buttons["questions.card.small-moment"].exists)
        app.terminate()
        app.launchArguments = ["--light"]
        app.launch()
        app.buttons["home.questions"].tap()
        XCTAssertTrue(answered.waitForExistence(timeout: 8))
        XCTAssertEqual(answered.label, "1 question answered")
        XCTAssertFalse(app.buttons["questions.card.small-moment"].exists)
    }
}
