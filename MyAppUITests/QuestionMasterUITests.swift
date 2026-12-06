import XCTest

final class QuestionMasterUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch() throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Question fixture/reset launches are confined to Simulator.")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--light"]
        app.launch()
        XCTAssertTrue(app.buttons["home.questions"].waitForExistence(timeout: 10))
        return app
        #endif
    }
    func testQuestionCardsRejectInBothDirectionsAndUpdateTheCount() throws {
        let app = try launch()
        app.buttons["home.questions"].tap()
        XCTAssertFalse(app.buttons["questions.category.People"].exists)
        XCTAssertFalse(app.buttons["questions.close"].exists)
        let question = app.buttons["questions.card.small-moment"]
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        question.tap()
        let selected = app.buttons["oracle.selected-question"]
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["oracle.record"].value as? String, "Idle")
        selected.swipeRight()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: selected)
        waitForExpectations(timeout: 5)
        app.buttons["home.questions"].tap()
        XCTAssertFalse(app.buttons["questions.card.small-moment"].exists)
        XCTAssertFalse(app.buttons["questions.card.small-moment-meaning"].exists)
        let next = app.buttons["questions.card.feel-yourself"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.swipeLeft()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: next)
        waitForExpectations(timeout: 5)
        app.swipeDown()
        let count = app.buttons["home.questions"].value as? String
        XCTAssertEqual(count, "13 questions available")
    }
    func testCancellingTextAnswerKeepsQuestionAvailable() throws {
        let app = try launch()
        app.buttons["home.questions"].tap()
        app.buttons["questions.card.small-moment"].tap()
        app.buttons["oracle.selected-question"].tap()
        let text = app.textViews["reflection.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap(); text.typeText("An unfinished thought")
        app.buttons["Cancel"].tap()
        app.buttons["home.questions"].tap()
        XCTAssertTrue(app.buttons["questions.card.small-moment"].waitForExistence(timeout: 5))
    }
}
