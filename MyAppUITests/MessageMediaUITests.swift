import XCTest

/// Simulator-only: these may create local test messages and must never reset or
/// send anything in a physical phone's journal.
final class MessageMediaUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func conversation() throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Chat media UI fixtures run only on Simulator.")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--light"]
        app.launch()
        app.buttons["tab.messages"].tap()
        app.buttons["New message"].tap()
        XCTAssertTrue(app.buttons["compose.person.tristan"].waitForExistence(timeout: 5))
        app.buttons["compose.person.tristan"].tap()
        XCTAssertTrue(app.textFields["message-input"].waitForExistence(timeout: 5) || app.textViews["message-input"].exists)
        return app
        #endif
    }

    func testAttachmentMenuAndGIFSourcesKeepNativeChatNavigation() throws {
        let app = try conversation()
        XCTAssertTrue(app.buttons["message-microphone"].exists)
        app.buttons["message-attachments"].tap()
        for title in ["Camera", "Photo Library", "From journal", "Files"] { XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 3)) }
        app.buttons["From journal"].tap()
        XCTAssertTrue(app.staticTexts["Share a photo"].waitForExistence(timeout: 3))
        app.buttons["Close"].tap()
        app.buttons["message-gif"].tap()
        XCTAssertTrue(app.buttons["chat.gif.photos"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["chat.gif.files"].exists)
        XCTAssertFalse(app.staticTexts["Stickers"].exists)
        app.buttons["Close"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["New message"].waitForExistence(timeout: 3))
    }

    func testNativeLibraryCanCancelWithoutSendingOrOpeningJournalCapture() throws {
        let app = try conversation()
        app.buttons["message-attachments"].tap()
        app.buttons["Photo Library"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["message-microphone"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["capture-mode.record"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "message.voice.play.")).count, 0)
    }

    func testHandsFreeVoiceCanCancelWithoutSending() throws {
        let app = try conversation()
        addUIInterruptionMonitor(withDescription: "Microphone permission") { alert in
            if alert.buttons["Allow"].exists { alert.buttons["Allow"].tap(); return true }
            if alert.buttons["OK"].exists { alert.buttons["OK"].tap(); return true }
            return false
        }
        app.buttons["message-microphone"].tap()
        if app.alerts.firstMatch.waitForExistence(timeout: 1) {
            let alert = app.alerts.firstMatch
            if alert.buttons["Allow"].exists { alert.buttons["Allow"].tap() }
            else if alert.buttons["OK"].exists { alert.buttons["OK"].tap() }
        }
        // A system permission alert cancels the first acquisition. Tap again
        // after granting permission if necessary.
        if !app.buttons["message.voice.cancel"].exists { app.buttons["message-microphone"].tap() }
        XCTAssertTrue(app.buttons["message.voice.cancel"].waitForExistence(timeout: 5))
        app.buttons["message.voice.cancel"].tap()
        XCTAssertTrue(app.buttons["message-gif"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "message.voice.play.")).count, 0)
    }

    func testHoldReleaseSendsVoiceAndSlideLeftCancelsNextRecording() throws {
        let app = try conversation()
        addUIInterruptionMonitor(withDescription: "Voice microphone permission") { alert in
            if alert.buttons["Allow"].exists { alert.buttons["Allow"].tap(); return true }
            if alert.buttons["OK"].exists { alert.buttons["OK"].tap(); return true }
            return false
        }
        let microphone = app.buttons["message-microphone"]
        let cancel = app.buttons["message.voice.cancel"]
        // Warm the actual microphone session through the accessible hands-free
        // path. A permission sheet cancels its first touch by design.
        var microphoneReady = false
        for _ in 0..<2 {
            microphone.tap()
            if app.alerts.firstMatch.waitForExistence(timeout: 1) {
                let alert = app.alerts.firstMatch
                if alert.buttons["Allow"].exists { alert.buttons["Allow"].tap() }
                else if alert.buttons["OK"].exists { alert.buttons["OK"].tap() }
            }
            let elapsed = app.staticTexts.matching(NSPredicate(format:
                "identifier == %@ AND label MATCHES %@ AND label != %@",
                "message.voice.recording", "[0-9]+:[0-5][0-9]", "0:00")).firstMatch
            if cancel.waitForExistence(timeout: 2), elapsed.waitForExistence(timeout: 8) {
                microphoneReady = true; break
            }
            if cancel.exists { cancel.tap() }
        }
        XCTAssertTrue(microphoneReady, "The Simulator microphone did not produce an actual recording.")
        guard microphoneReady else { return }
        cancel.tap()
        XCTAssertTrue(app.buttons["message-gif"].waitForExistence(timeout: 3))
        let voices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "message.voice.play."))
        XCTAssertEqual(voices.count, 0)

        // The earlier ~1s clip could finish before XCTest's app-idle wait
        // and first playback predicate poll. Keep a real playback window for
        // both the Pause assertion and interruption by the next recording.
        microphone.press(forDuration: 6.0) // Lift sends through the normal recorder callback.
        XCTAssertTrue(voices.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(voices.count, 1)
        let play = voices.firstMatch
        play.tap()
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Pause voice message"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 5), .completed)
        let sentVoice = XCTAttachment(screenshot: app.screenshot())
        sentVoice.name = "Voice-Sent-Playing-Before-Next-Recording"
        sentVoice.lifetime = .keepAlways
        add(sentVoice)

        let start = microphone.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 1.0, thenDragTo: start.withOffset(CGVector(dx: -130, dy: 0)))
        XCTAssertTrue(app.buttons["message-gif"].waitForExistence(timeout: 3))
        XCTAssertEqual(voices.count, 1, "Sliding left must discard the second recording instead of sending it.")
        XCTAssertEqual(play.label, "Play voice message", "Starting the microphone must pause the playing voice bubble.")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Voice-Sent-And-Slide-Cancel"; screenshot.lifetime = .keepAlways
        add(screenshot)
    }

}
