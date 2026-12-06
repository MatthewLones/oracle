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
        app.launch(); return app
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func dismissNotice(_ app: XCUIApplication) {
        if app.otherElements["discovery.notice"].waitForExistence(timeout: 2) {
            capture(app, "Oracle Discovery Notice")
            app.buttons["discovery.notice.close"].tap()
        }
    }
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !element.isHittable { app.scrollViews["profile.recordings"].swipeUp() }
        XCTAssertTrue(element.isHittable)
    }
    func testHomeHasFourTabsAndSeparateRecordingVideoAndCallControls() {
        let app = launch()
        let orb = app.buttons["oracle.record"]
        XCTAssertTrue(orb.waitForExistence(timeout: 8))
        XCTAssertEqual(orb.frame.midX, app.frame.midX, accuracy: 2)
        XCTAssertEqual(orb.value as? String, "Idle")
        XCTAssertFalse(app.staticTexts["home-date"].exists)
        XCTAssertFalse(app.buttons["home.settings"].exists)
        XCTAssertFalse(app.buttons["home.capture.audio"].exists)
        XCTAssertFalse(app.buttons["tab.capture"].exists)
        let video = app.buttons["home.capture.video"], call = app.buttons["oracle.call"]
        XCTAssertGreaterThanOrEqual(video.frame.width, 55)
        XCTAssertGreaterThanOrEqual(call.frame.width, 55)
        XCTAssertLessThan(video.frame.midY, orb.frame.midY)
        XCTAssertLessThan(call.frame.midY, orb.frame.midY)
        XCTAssertLessThan(call.frame.midX, orb.frame.midX)
        XCTAssertGreaterThan(video.frame.midX, orb.frame.midX)
        let tabs = ["home", "friends", "messages", "profile"].map { app.buttons["tab.\($0)"] }
        for index in 1..<tabs.count { XCTAssertLessThan(tabs[index - 1].frame.midX, tabs[index].frame.midX) }
        capture(app, "Oracle Recorder Home")
        video.tap()
        XCTAssertTrue(app.buttons["camera-shutter"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["capture-mode.audio"].exists)
        XCTAssertFalse(app.buttons["capture-mode.record"].exists)
        capture(app, "Oracle Camera Drawer")
        app.buttons["close-capture"].tap()
    }
    func testOrdinaryRecordingGetsSavedAcknowledgementAndPoints() {
        let app = launch(["--capture-fixture-audio"])
        let orb = app.buttons["oracle.record"]
        let initialButtonY = app.buttons["home.capture.video"].frame.midY
        orb.tap()
        expectation(for: NSPredicate(format: "value == %@", "Recording"), evaluatedWith: orb)
        waitForExpectations(timeout: 5)
        XCTAssertLessThan(app.buttons["home.capture.video"].frame.midY, initialButtonY - 20)
        capture(app, "Oracle Recording Focus")
        orb.tap()
        XCTAssertTrue(app.staticTexts["Saved to profile"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["+25"].exists)
        capture(app, "Oracle Saved Recording Boost")
    }
    func testDailyJournalCitationsOpenTheSourceAtTheCitedTime() {
        let app = launch()
        app.buttons["tab.profile"].tap()
        let bullet = app.buttons["journal.bullet.journal-demo-0-1"]
        scrollTo(bullet, in: app)
        let timestamp = bullet.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]{2}:[0-9]{2}")).firstMatch.label
        capture(app, "Oracle Daily Journal")
        bullet.tap()
        let source = app.descendants(matching: .any)["source.recording"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "value == %@", "Starting at \(timestamp)"), evaluatedWith: source)
        waitForExpectations(timeout: 8)
        XCTAssertTrue(app.staticTexts["Demo recording"].exists)
        capture(app, "Oracle Journal Source Moment")
    }
    func testAnsweredQuestionCanBeReadFromTheProfileCard() {
        let app = launch()
        app.buttons["home.questions"].tap()
        app.buttons["questions.card.small-moment"].tap()
        app.buttons["oracle.selected-question"].tap()
        let answer = "A walk beside the lake helped me clear my head."
        let text = app.textViews["reflection.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap(); text.typeText(answer)
        app.buttons["reflection.text.save"].tap()
        XCTAssertTrue(app.otherElements["reflection.reward"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["tab.profile"].tap()
        XCTAssertTrue(app.buttons["profile.questions"].waitForExistence(timeout: 5))
        app.buttons["profile.questions"].tap()
        app.buttons["history.question.small-moment"].tap()
        XCTAssertTrue(app.staticTexts[answer].waitForExistence(timeout: 5))
        capture(app, "Oracle Profile Question Answer")
    }
    func testQuestionSelectionTextAnswerRewardAndFollowup() {
        let app = launch()
        app.buttons["home.questions"].tap()
        let question = app.buttons["questions.card.small-moment"]
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        capture(app, "Oracle Questions")
        question.tap()
        let selected = app.buttons["oracle.selected-question"]
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["oracle.record"].value as? String, "Idle")
        capture(app, "Oracle Selected Question")
        selected.tap()
        let text = app.textViews["reflection.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap(); text.typeText("The walk home with my friend. We finally had time to slow down and talk about what mattered this week.")
        app.buttons["reflection.text.save"].tap()
        XCTAssertTrue(app.otherElements["reflection.reward"].waitForExistence(timeout: 5))
        capture(app, "Oracle Reflection Reward")
        app.buttons["Done"].tap()
        XCTAssertFalse(app.buttons["oracle.selected-question"].exists)
        app.buttons["home.questions"].tap()
        XCTAssertFalse(app.buttons["questions.card.small-moment"].exists)
        let followup = app.buttons["questions.card.small-moment-meaning"]
        for _ in 0..<6 where !followup.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(followup.isHittable)
        app.terminate(); app.launchArguments = ["--light"]; app.launch()
        app.buttons["home.questions"].tap()
        XCTAssertFalse(app.buttons["questions.card.small-moment"].exists)
    }
    func testOrbAudioAnswerSavesAndEarnsPointsWithoutTranscriptUI() {
        let app = launch(["--capture-fixture-audio"])
        app.buttons["home.questions"].tap()
        app.buttons["questions.card.small-moment"].tap()
        let orb = app.buttons["oracle.record"]
        orb.tap()
        let recording = NSPredicate(format: "value == %@", "Recording")
        expectation(for: recording, evaluatedWith: orb)
        waitForExpectations(timeout: 5)
        capture(app, "Oracle Recording Answer")
        orb.tap()
        XCTAssertTrue(app.otherElements["reflection.reward"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["tab.profile"].tap()
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.recording.publication-")).firstMatch
        scrollTo(saved, in: app)
        saved.tap()
        XCTAssertTrue(app.buttons["play-audio"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["oracle.transcript.user"].exists)
    }
    func testQuestionVideoUsesCameraOnlyThenShowsReward() {
        let app = launch(["--capture-fixture-video"])
        app.buttons["home.questions"].tap()
        app.buttons["questions.card.small-moment"].tap()
        app.buttons["home.capture.video"].tap()
        XCTAssertTrue(app.otherElements["reflection.reward"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["capture-mode.audio"].exists)
        capture(app, "Oracle Video Answer Reward")
    }
    func testDiscoverNoticeCountsFriendsSwipeAndSearch() {
        let app = launch()
        app.buttons["tab.friends"].tap()
        dismissNotice(app)
        XCTAssertTrue(app.buttons["discovery.search"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Your QR code"].exists)
        XCTAssertTrue(app.staticTexts["Found You"].exists)
        XCTAssertTrue(app.staticTexts["Waiting On"].exists)
        XCTAssertTrue(app.staticTexts["discovery.count.incoming"].exists)
        capture(app, "Oracle Discover Piles")
        app.buttons["discovery.mode.friends"].tap()
        XCTAssertTrue(app.scrollViews["friends.rolodex"].waitForExistence(timeout: 5))
        let friend = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "friends.person.")).firstMatch
        XCTAssertTrue(friend.waitForExistence(timeout: 5))
        capture(app, "Oracle Friends Rolodex")
        app.scrollViews["friends.rolodex"].swipeRight()
        app.buttons["discovery.search"].tap()
        let foundOrb = app.buttons["discovery.orb"].waitForExistence(timeout: 5)
        capture(app, "Oracle Discovery Search Position")
        if !foundOrb { print(app.debugDescription) }
        XCTAssertTrue(foundOrb)
        capture(app, "Oracle Discovery Prompt Orb")
        app.buttons["discovery.orb.chat"].tap()
        let prompt = app.textFields["discovery.prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.tap(); prompt.typeText("A friend to go on long walks with")
        app.buttons["oracle.submit"].tap()
        XCTAssertTrue(app.otherElements["oracle.thinking"].waitForExistence(timeout: 5))
        capture(app, "Oracle Discovery Loading")
        let candidate = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.candidate.candidate-")).firstMatch
        XCTAssertTrue(candidate.waitForExistence(timeout: 10))
        capture(app, "Oracle Discovery Search")
        let firstID = candidate.identifier
        candidate.swipeLeft()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons[firstID])
        waitForExpectations(timeout: 5)
        let next = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.candidate.candidate-")).firstMatch
        let secondID = next.identifier
        next.swipeRight()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons[secondID])
        waitForExpectations(timeout: 5)
    }
    func testDiscoveryPromptSnapsBelowPilesAndBack() {
        let app = launch()
        app.buttons["tab.friends"].tap()
        dismissNotice(app)
        let scroll = app.scrollViews["discovery.home.scroll"]
        scroll.swipeUp()
        let orb = app.buttons["discovery.orb"]
        XCTAssertTrue(orb.waitForExistence(timeout: 5))
        XCTAssertTrue(orb.isHittable)
        let chat = app.buttons["discovery.orb.chat"]
        XCTAssertTrue(chat.isHittable)
        XCTAssertGreaterThan(chat.frame.midX, orb.frame.midX)
        XCTAssertLessThan(chat.frame.midY, orb.frame.midY)
        capture(app, "Oracle Snapped Discovery Orb")
        scroll.swipeDown()
        XCTAssertTrue(app.buttons["discovery.pile.incoming"].isHittable)
    }
    func testDiscoveryUnwrapShowsProfileCardAndActivityWithoutBook() {
        let app = launch()
        app.buttons["tab.friends"].tap()
        XCTAssertTrue(app.buttons["discovery.notice.open"].waitForExistence(timeout: 5))
        app.buttons["discovery.notice.open"].tap()
        XCTAssertTrue(app.otherElements["discovery.comparison"].waitForExistence(timeout: 5))
        capture(app, "Oracle Shared Comparison")
        app.buttons["discovery.ready-to-unwrap"].tap()
        let wrapping = app.buttons["discovery.unwrap"]
        XCTAssertTrue(wrapping.waitForExistence(timeout: 5))
        wrapping.tap()
        XCTAssertTrue(app.buttons["profile.share"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["profile.username"].exists)
        XCTAssertFalse(app.buttons["discovery.profile.book"].exists)
        XCTAssertFalse(app.buttons["discovery.profile.source"].exists)
        capture(app, "Oracle Unwrapped Profile")
        app.scrollViews["discovery.card.scroll"].swipeUp()
        XCTAssertTrue(app.descendants(matching: .any)["discovery.deck.activity"].waitForExistence(timeout: 5))
        capture(app, "Oracle First Activity")
    }
    func testSavedFriendProfileKeepsTorontoPlansAndAnUnsentChatDraft() {
        let app = launch()
        app.buttons["tab.friends"].tap()
        dismissNotice(app)
        app.buttons["discovery.mode.friends"].tap()
        let friend = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "friends.person.")).firstMatch
        XCTAssertTrue(friend.waitForExistence(timeout: 5)); friend.tap()
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.activity.chat."))
        var plan = choices.firstMatch
        for _ in 0..<6 {
            if let visible = choices.allElementsBoundByIndex.first(where: { $0.isHittable }) { plan = visible; break }
            app.scrollViews["profile.recordings"].swipeUp()
        }
        XCTAssertTrue(plan.isHittable)
        plan.tap()
        let draft = app.textFields["message-input"]
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        XCTAssertTrue((draft.value as? String)?.hasPrefix("Want to check out ") == true)
        capture(app, "Oracle Toronto Plan Chat Draft")
    }
    func testProfileKnowledgeCardStatsIntegrationsAndVoiceSettings() {
        let app = launch()
        app.buttons["tab.profile"].tap()
        let card = app.otherElements["profile.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.otherElements["profile.knowledge"].exists)
        capture(app, "Oracle Knowledge Profile")
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["profile.statistics.count"].waitForExistence(timeout: 5))
        capture(app, "Oracle Profile Statistics")
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        app.buttons["settings"].tap()
        let voice = app.buttons["oracle.settings.voice"]
        for _ in 0..<4 where !voice.isHittable { app.scrollViews.firstMatch.swipeUp() }
        voice.tap(); app.buttons["Pearl"].tap()
        app.buttons["oracle.settings.accent"].tap(); app.buttons["British"].tap()
        app.buttons["oracle.settings.style"].tap(); app.buttons["Calm"].tap()
        capture(app, "Oracle Call Voice Settings")
        app.buttons["settings.close"].tap()
        let integrations = app.buttons["profile.integrations"]
        scrollTo(integrations, in: app); integrations.tap()
        XCTAssertTrue(app.staticTexts["No connections"].waitForExistence(timeout: 5))
    }
    func testSavedCallsHaveAudioButNoVisibleTranscript() {
        let app = launch(["--oracle-call-preview"])
        app.buttons["tab.profile"].tap()
        let call = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.recording.oracle-call-")).firstMatch
        scrollTo(call, in: app)
        XCTAssertTrue(call.staticTexts["Oracle"].exists)
        call.tap()
        XCTAssertTrue(app.buttons["play-audio"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Can you hear me?"].exists)
        XCTAssertFalse(app.staticTexts["Yes, I can hear you."].exists)
        capture(app, "Oracle Saved Call Audio")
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
}
