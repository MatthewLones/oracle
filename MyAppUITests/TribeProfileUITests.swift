import XCTest

final class OracleProfileUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Fixture launches belong only on Simulator.")
        #endif
    }
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--snapshot", "--light"] + extra
        app.launch()
        return app
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    func testHomeVoiceControlsAndDiscoverNavigation() {
        let app = launch()
        XCTAssertTrue(app.buttons["oracle.call"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["oracle.call"].frame.midX, app.frame.midX, accuracy: 2)
        XCTAssertTrue(app.staticTexts["home-date"].exists)
        XCTAssertTrue(app.buttons["home.settings"].exists)
        XCTAssertTrue(app.buttons["home.questions"].exists)
        XCTAssertTrue(app.buttons["home.capture.video"].exists)
        XCTAssertTrue(app.buttons["home.capture.audio"].exists)
        let tabs = ["home", "friends", "capture", "messages", "profile"].map { app.buttons["tab.\($0)"] }
        for index in 1..<tabs.count { XCTAssertLessThan(tabs[index - 1].frame.midX, tabs[index].frame.midX) }
        XCTAssertFalse(app.scrollViews["home-feed"].exists)
        capture(app, "Oracle Voice Home")
        app.buttons["home.capture.audio"].tap()
        XCTAssertTrue(app.buttons["audio-record"].waitForExistence(timeout: 5))
        app.buttons["close-capture"].tap()
        app.buttons["home.capture.video"].tap()
        XCTAssertTrue(app.buttons["camera-shutter"].waitForExistence(timeout: 5))
        app.buttons["close-capture"].tap()
        app.buttons["tab.friends"].tap()
        XCTAssertTrue(app.staticTexts["Found You"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Waiting On"].exists)
        XCTAssertFalse(app.buttons["oracle.call"].exists)
        capture(app, "Oracle Discover")
        app.buttons["tab.messages"].tap()
        XCTAssertTrue(app.staticTexts["Messages"].waitForExistence(timeout: 5))
    }
    func testProfileCardFlipsAndVoicePreferencesAreSelectable() {
        let app = launch()
        app.buttons["home.settings"].tap()
        XCTAssertTrue(app.buttons["oracle.settings.voice"].waitForExistence(timeout: 5))
        app.buttons["oracle.settings.voice"].tap()
        app.buttons["Pearl"].tap()
        app.buttons["oracle.settings.accent"].tap()
        app.buttons["British"].tap()
        app.buttons["oracle.settings.style"].tap()
        app.buttons["Calm"].tap()
        capture(app, "Oracle Voice Settings")
        app.buttons["settings.close"].tap()
        app.buttons["tab.profile"].tap()
        let card = app.otherElements["profile.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        capture(app, "Oracle Profile Card Front")
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["profile.statistics.count"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["profile.statistics.minutes"].exists)
        XCTAssertTrue(app.staticTexts["profile.statistics.streak"].exists)
        XCTAssertTrue(app.buttons["tab.home"].isHittable)
        XCTAssertTrue(app.buttons["tab.profile"].isHittable)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.day.options.")).firstMatch.isHittable)
        Thread.sleep(forTimeInterval: 0.6)
        capture(app, "Oracle Profile Card Stats")
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["oracle.settings.style"].exists)
    }
    func testProfileMatchesDailyContactLayoutAndDevSwitchesAccount() {
        let app = launch()
        app.buttons["tab.profile"].tap()
        XCTAssertTrue(app.staticTexts["profile.username"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["profile.username"].label, "johnstone_")
        XCTAssertTrue(app.buttons["profile.share"].exists)
        XCTAssertTrue(app.buttons["settings"].exists)
        XCTAssertFalse(app.staticTexts["Recaps"].exists)
        XCTAssertFalse(app.buttons["profile-book"].exists)
        XCTAssertFalse(app.staticTexts["Getting Started:"].exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.day.add.")).firstMatch.exists)
        let recording = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.recording.")).firstMatch
        let duration = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.duration.")).firstMatch
        XCTAssertTrue(duration.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(duration.frame.maxY, recording.frame.maxY)
        XCTAssertGreaterThanOrEqual(duration.frame.minY, recording.frame.minY)
        capture(app, "Oracle Profile")
        app.buttons["settings"].tap()
        XCTAssertTrue(app.staticTexts["Make yourself at home"].waitForExistence(timeout: 5))
        app.buttons["settings.dev"].tap()
        let matt = app.buttons["dev.account.matt"]
        for _ in 0..<5 where !matt.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(matt.isHittable)
        matt.tap()
        XCTAssertTrue(app.staticTexts["profile.username"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["profile.username"].label, "matt")
        capture(app, "Oracle Matt Profile")
        app.terminate(); app.launchArguments = ["--light"]; app.launch()
        app.buttons["tab.profile"].tap()
        XCTAssertEqual(app.staticTexts["profile.username"].label, "matt")
    }
    func testOracleCallsHaveDistinctTilesAndSavedTranscripts() {
        let app = launch(["--oracle-call-preview"])
        app.buttons["tab.profile"].tap()
        let call = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.recording.oracle-call-")).firstMatch
        XCTAssertTrue(call.waitForExistence(timeout: 5))
        XCTAssertTrue(call.staticTexts["Oracle"].exists)
        capture(app, "Oracle Saved Call Tile")
        call.tap()
        XCTAssertTrue(app.staticTexts["Can you hear me?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Yes, I can hear you."].exists)
        capture(app, "Oracle Saved Call Transcript")
    }
    func testOnlyVideoAndAudioCaptureModesRemain() {
        let app = launch()
        app.buttons["tab.profile"].tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.day.add.")).firstMatch.tap()
        XCTAssertTrue(app.buttons["capture-mode.record"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["capture-mode.audio"].exists)
        XCTAssertFalse(app.buttons["capture-mode.photo"].exists)
        XCTAssertFalse(app.buttons["capture-mode.library"].exists)
        XCTAssertFalse(app.buttons["capture-mode.note"].exists)
        app.buttons["capture-mode.audio"].tap()
        XCTAssertTrue(app.buttons["audio-record"].waitForExistence(timeout: 5))
        capture(app, "Oracle Audio Capture")
    }
    func testContactsCanBeEditedAndPersistOnTheProfile() {
        let app = launch()
        app.buttons["tab.profile"].tap()
        app.buttons["settings"].tap()
        app.buttons["Edit profile"].tap()
        let form = app.collectionViews.firstMatch
        let instagram = app.textFields["profile.edit.instagram"]
        for _ in 0..<5 where !instagram.isHittable { form.swipeUp() }
        instagram.tap(); instagram.typeText("evan.test")
        let snapchat = app.textFields["profile.edit.snapchat"]
        snapchat.tap(); snapchat.typeText("evan.snap")
        let phone = app.textFields["profile.edit.phone"]
        phone.tap(); phone.typeText("5550100")
        let save = app.buttons["Save Changes"]
        for _ in 0..<5 where !save.isHittable { form.swipeUp() }
        save.tap()
        app.buttons["settings.close"].tap()
        XCTAssertEqual(app.descendants(matching: .any)["profile.contact.instagram"].label, "Instagram: evan.test")
        XCTAssertEqual(app.descendants(matching: .any)["profile.contact.snapchat"].label, "Snapchat: evan.snap")
        XCTAssertEqual(app.descendants(matching: .any)["profile.contact.phone"].label, "Phone number: 5550100")
    }
    func testVideoSavesImmediatelyToProfileWithoutComposer() {
        assertImmediateSave(kind: "video")
    }
    func testAudioSavesImmediatelyToProfileWithoutComposer() {
        assertImmediateSave(kind: "audio")
    }
    private func assertImmediateSave(kind: String) {
        let app = launch(["--capture-fixture-\(kind)"])
        app.buttons["tab.capture"].tap()
        let recording = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.recording.publication-")).firstMatch
        XCTAssertTrue(recording.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["profile.username"].exists)
        XCTAssertFalse(app.buttons["composer.publish"].exists)
        capture(app, "Oracle saved \(kind)")
        recording.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
    }
}
