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
    func testQuestionCategoriesFilterAndSelectionWaitsForRecording() throws {
        let app = try launch()
        app.buttons["home.questions"].tap()
        app.buttons["questions.category.People"].tap()
        XCTAssertFalse(app.buttons["questions.card.small-moment"].exists)
        let question = app.buttons["questions.card.learned-from-someone"]
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        question.tap()
        XCTAssertTrue(app.buttons["oracle.selected-question"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["oracle.record"].value as? String, "Idle")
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
