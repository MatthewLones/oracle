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
        if app.buttons["discovery.drawer.close"].waitForExistence(timeout: 2) {
            capture(app, "Oracle Discovery Batch")
            app.buttons["discovery.drawer.close"].tap()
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
        XCTAssertTrue(app.staticTexts["+30"].exists)
        capture(app, "Oracle Saved Recording Boost")
    }
    func testDailyJournalCitationsOpenTheSourceAtTheCitedTime() {
        let app = launch()
        app.buttons["tab.profile"].tap()
        let more = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "journal.more.")).firstMatch
        scrollTo(more, in: app)
        XCTAssertTrue(more.isHittable)
        XCTAssertFalse(app.buttons["journal.bullet.journal-demo-0-1"].exists)
        capture(app, "Oracle Short Note Preview")
        more.tap()
        XCTAssertTrue(app.descendants(matching: .any)["profile.notes.full"].firstMatch.waitForExistence(timeout: 5))
        let bullet = app.buttons["journal.bullet.journal-demo-0-1"]
        for _ in 0..<5 where !bullet.isHittable { app.scrollViews.firstMatch.swipeUp() }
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
        XCTAssertFalse(app.staticTexts["Gaining levels"].exists)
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
        XCTAssertEqual(app.buttons["home.questions"].value as? String, "10 questions available")
        app.buttons["home.questions"].tap()
        XCTAssertFalse(app.buttons["questions.card.small-moment"].exists)
        let followup = app.buttons["questions.card.small-moment-meaning"]
        for _ in 0..<6 where !followup.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(followup.isHittable)
        app.terminate(); app.launchArguments = ["--light"]; app.launch()
        XCTAssertEqual(app.buttons["home.questions"].value as? String, "11 questions available")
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
    func testVideoSaveKeepsOracleSelectedAndStillAcknowledgesSave() {
        let app = launch(["--capture-fixture-video"])
        app.buttons["home.capture.video"].tap()
        XCTAssertTrue(app.staticTexts["Saved to profile"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["oracle.record"].isHittable)
        XCTAssertTrue(app.buttons["tab.home"].isSelected)
        XCTAssertFalse(app.buttons["profile.share"].exists)
        capture(app, "Oracle Video Saved On Home")
    }


    func testAnswerRewardKeepsStreakOnTheProfileCardOnly() {
        let app = launch()
        XCTAssertTrue(app.buttons["oracle.record"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["reflection.streak.badge"].exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.streak.")).firstMatch.exists)
        app.buttons["home.questions"].tap(); app.buttons["questions.card.small-moment"].tap()
        app.buttons["oracle.selected-question"].tap()
        let field = app.textViews["reflection.text"]
        XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("A long walk with a friend gave me space to think.")
        app.buttons["reflection.text.save"].tap()
        XCTAssertTrue(app.otherElements["reflection.reward"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["1.2×"].exists)
        XCTAssertTrue(app.staticTexts["+48"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["reflection.streak"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Gaining levels"].exists)
        app.buttons["reflection.multiplier.info"].tap()
        XCTAssertTrue(app.staticTexts["reflection.multiplier.reason"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["reflection.multiplier.reason"].label.contains("recording length"))
        capture(app, "Oracle Multiplier Explanation")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        capture(app, "Oracle Reward Without Streak")
        app.buttons["Done"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["reflection.streak.badge"].exists)
        capture(app, "Oracle Home Without Streak")
        app.buttons["tab.profile"].tap()
        let badge = app.descendants(matching: .any)["profile.streak.matt"].firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        XCTAssertEqual(badge.value as? String, "24 days")
        let avatar = app.buttons["profile.avatar.matt"]
        XCTAssertGreaterThan(badge.frame.minY, avatar.frame.maxY)
        XCTAssertEqual(badge.frame.midX, avatar.frame.midX, accuracy: 2)
        capture(app, "Oracle Matt Identity Streak")
    }
    func testFriendStreakAppearsOnlyAfterOpeningTheirProfileCard() {
        let app = launch()
        app.buttons["tab.friends"].tap(); dismissNotice(app)
        app.buttons["discovery.mode.friends"].tap()
        let badges = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.streak."))
        XCTAssertFalse(badges.firstMatch.exists)
        let friend = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "friends.person.")).firstMatch
        XCTAssertTrue(friend.waitForExistence(timeout: 5))
        let id = String(friend.identifier.dropFirst("friends.person.".count))
        friend.tap()
        let badge = app.descendants(matching: .any)["profile.streak.\(id)"].firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        XCTAssertNotEqual(badge.value as? String, "0 days")
        XCTAssertGreaterThan(badge.frame.minY, app.buttons["profile.avatar.\(id)"].frame.maxY)
        XCTAssertFalse(app.buttons["profile.share"].exists)
        XCTAssertFalse(app.otherElements["profile.knowledge"].exists)
        XCTAssertFalse(app.buttons["profile.sources.more"].exists)
        XCTAssertFalse(app.buttons["profile.notes.more"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["profile.connection"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["profile.contact.instagram"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["profile.contact.snapchat"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["profile.contact.phone"].firstMatch.exists)
        capture(app, "Oracle Private Friend Profile")
        let done = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "activity.done.")).firstMatch
        for _ in 0..<5 where !done.isHittable { app.scrollViews["profile.recordings"].swipeUp() }
        XCTAssertTrue(done.isHittable)
        let planID = String(done.identifier.dropFirst("activity.done.".count)); done.tap()
        XCTAssertTrue(app.descendants(matching: .any)["activity.completed.\(planID)"].firstMatch.waitForExistence(timeout: 4))
        capture(app, "Oracle Shared Activity Done")
    }
    func testQueuedQuestionStaysAboveTheVideoPreview() {
        let app = launch()
        app.buttons["home.questions"].tap(); app.buttons["questions.card.small-moment"].tap()
        app.buttons["home.capture.video"].tap()
        let prompt = app.staticTexts["capture.queued-question"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertLessThan(prompt.frame.midY, app.buttons["camera-shutter"].frame.minY)
        capture(app, "Oracle Queued Video Question")
        app.buttons["close-capture"].tap()
    }
    func testFoundYouDeclineRemovesTheSwipedCard() {
        let app = launch(); app.buttons["tab.friends"].tap(); dismissNotice(app)
        app.buttons["discovery.pile.incoming"].tap()
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.entry.")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let id = card.identifier
        card.swipeLeft()
        XCTAssertTrue(app.buttons[id].waitForNonExistence(timeout: 5))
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
        XCTAssertTrue(app.descendants(matching: .any)["discovery.poke.sent"].firstMatch.waitForExistence(timeout: 2))
        capture(app, "Oracle Poke Sent")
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
        let entry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.entry.")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()
        XCTAssertTrue(app.otherElements["discovery.comparison"].waitForExistence(timeout: 5))
        capture(app, "Oracle Shared Comparison")
        app.buttons["discovery.ready-to-unwrap"].tap()
        let wrapping = app.buttons["discovery.unwrap"]
        XCTAssertTrue(wrapping.waitForExistence(timeout: 5))
        wrapping.tap()
        XCTAssertTrue(app.staticTexts["profile.username"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["profile.share"].exists)
        XCTAssertFalse(app.buttons["discovery.profile.book"].exists)
        XCTAssertFalse(app.buttons["discovery.profile.source"].exists)
        capture(app, "Oracle Unwrapped Profile")
        app.scrollViews["discovery.card.scroll"].swipeUp()
        XCTAssertTrue(app.descendants(matching: .any)["discovery.deck.activity"].waitForExistence(timeout: 5))
        let plan = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.first-plan.")).firstMatch
        for _ in 0..<4 where !plan.isHittable { app.scrollViews["discovery.card.scroll"].swipeUp() }
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(plan.frame.height, 300)
        XCTAssertGreaterThan(plan.frame.width, app.frame.width * 0.75)
        capture(app, "Oracle Full Size First Meet Activity")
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
        XCTAssertTrue(app.descendants(matching: .any)["message.draft-activity"].firstMatch.exists)
        XCTAssertEqual(draft.value as? String, "Send a message…")
        app.buttons["send-message"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "message.activity.")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["message.draft-activity"].firstMatch.exists)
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
        XCTAssertTrue(app.descendants(matching: .any)["integrations.hub"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["integration.option.claude"].exists)
    }
    func testIntegrationCatalogDemoContextAndSavedConnectionCards() {
        let app = launch()
        app.buttons["tab.profile"].tap()
        let entry = app.buttons["profile.integrations"]; scrollTo(entry, in: app); entry.tap()
        XCTAssertTrue(app.descendants(matching: .any)["integrations.hub"].firstMatch.waitForExistence(timeout: 5))
        for id in ["chatgpt", "claude", "metaAI", "gemini", "grok", "instagram", "linkedIn", "x", "facebook", "notion", "obsidian", "googleDocs", "appleNotes", "evernote", "files", "googleCalendar", "appleCalendar", "outlookCalendar", "reminders", "todoist"] {
            XCTAssertTrue(app.buttons["integration.option.\(id)"].exists, id)
        }
        capture(app, "Oracle Integration Catalog")
        app.buttons["integration.option.claude"].tap()
        app.buttons["integration.demo"].tap()
        XCTAssertTrue(app.staticTexts["Demo preview"].waitForExistence(timeout: 5))
        let item = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "integration.item.")).firstMatch
        for _ in 0..<3 where !item.isHittable { app.scrollViews.firstMatch.swipeUp() }
        capture(app, "Oracle Claude Imported Context")
        if !item.exists { print(app.debugDescription.split(separator: "\n").filter { $0.contains("integration.") || $0.contains("How I recharge") }.joined(separator: "\n")) }
        XCTAssertTrue(item.isHittable); item.tap()
        XCTAssertTrue(app.descendants(matching: .any)["integration.item.full"].firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["integration.connected.claude"].waitForExistence(timeout: 5))
        let instagram = app.buttons["integration.option.instagram"]
        for _ in 0..<4 where !instagram.isHittable { app.scrollViews.firstMatch.swipeUp() }
        instagram.tap(); app.buttons["integration.demo"].tap()
        XCTAssertTrue(app.staticTexts["Demo preview"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.scrollViews.firstMatch.swipeDown(); app.scrollViews.firstMatch.swipeDown()
        capture(app, "Oracle Saved Integration Cards")
        app.terminate(); app.launchArguments = ["--light"]; app.launch()
        app.buttons["tab.profile"].tap(); let row = app.buttons["profile.integrations"]; scrollTo(row, in: app); row.tap()
        XCTAssertTrue(app.buttons["integration.connected.claude"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["integration.connected.instagram"].exists)
    }
    func testMattProfileHasExpandablePortraitNotesAndSources() {
        let app = launch()
        app.buttons["tab.profile"].tap()
        XCTAssertEqual(app.staticTexts["profile.username"].label, "mattlones")
        XCTAssertTrue(app.staticTexts["Matt Lones"].exists)
        let more = app.buttons["profile.knowledge.more"]
        scrollTo(more, in: app); capture(app, "Oracle Compact Matt Profile"); more.tap()
        XCTAssertTrue(app.descendants(matching: .any)["profile.knowledge.full"].firstMatch.waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Early years")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "As a child, Matt")).firstMatch.waitForExistence(timeout: 5))
        capture(app, "Oracle Detailed Matt Portrait")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let notes = app.buttons["profile.notes.more"]
        scrollTo(notes, in: app); notes.tap()
        XCTAssertTrue(app.descendants(matching: .any)["profile.notes.full"].firstMatch.waitForExistence(timeout: 5))
        capture(app, "Oracle Full Notes History")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let sources = app.buttons["profile.sources.more"]
        scrollTo(sources, in: app); sources.tap()
        XCTAssertTrue(app.descendants(matching: .any)["profile.sources.full"].firstMatch.waitForExistence(timeout: 5))
        capture(app, "Oracle Full Source History")
    }
    func testBothComparisonColumnsScrollThroughTheDeeperPortrait() {
        let app = launch()
        app.buttons["tab.friends"].tap()
        let entry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.entry.")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5)); entry.tap()
        let mine = app.scrollViews["discovery.comparison.you"]
        let theirs = app.scrollViews["discovery.comparison.them"]
        XCTAssertTrue(mine.waitForExistence(timeout: 5)); XCTAssertTrue(theirs.exists)
        let beforeMine = mine.screenshot().pngRepresentation
        let beforeTheirs = theirs.screenshot().pngRepresentation
        mine.swipeUp(); theirs.swipeUp()
        XCTAssertNotEqual(beforeMine, mine.screenshot().pngRepresentation)
        XCTAssertNotEqual(beforeTheirs, theirs.screenshot().pngRepresentation)
        capture(app, "Oracle Comparison Deeper Values")
        app.buttons["discovery.ready-to-unwrap"].tap()
        XCTAssertTrue(app.buttons["discovery.unwrap"].waitForExistence(timeout: 5))
    }
    func testIncomingSwipeOpensTheUnwrapJourneyWithoutReadyQueue() {
        let app = launch()
        app.buttons["tab.friends"].tap(); dismissNotice(app)
        app.buttons["discovery.pile.incoming"].tap()
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.entry.")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.swipeRight()
        XCTAssertTrue(app.buttons["discovery.unwrap"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Ready to unwrap"].exists)
        capture(app, "Oracle Personal Wrapped Note")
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
        for _ in 0..<5 {
            let limit = app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY - 12 : app.frame.height
            if instagram.isHittable && instagram.frame.maxY < limit { break }
            let startY = min(form.frame.maxY - 70, limit - 45)
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: form.frame.minX + 8, dy: startY))
            let end = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: form.frame.minX + 8, dy: form.frame.minY + 70))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        let instagramCount = (instagram.value as? String)?.count ?? 0
        instagram.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        instagram.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: instagramCount) + "evan.test")
        let snapchat = app.textFields["profile.edit.snapchat"]
        for _ in 0..<5 {
            let limit = app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY - 12 : app.frame.height
            if snapchat.isHittable && snapchat.frame.maxY < limit { break }
            let startY = min(form.frame.maxY - 70, limit - 45)
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: form.frame.minX + 8, dy: startY))
            let end = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: form.frame.minX + 8, dy: form.frame.minY + 70))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        let snapchatCount = (snapchat.value as? String)?.count ?? 0
        snapchat.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        snapchat.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: snapchatCount) + "evan.snap")
        let phone = app.textFields["profile.edit.phone"]
        for _ in 0..<5 {
            let limit = app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY - 12 : app.frame.height
            if phone.isHittable && phone.frame.maxY < limit { break }
            let startY = min(form.frame.maxY - 70, limit - 45)
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: form.frame.minX + 8, dy: startY))
            let end = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: form.frame.minX + 8, dy: form.frame.minY + 70))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        let phoneCount = (phone.value as? String)?.count ?? 0
        phone.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        phone.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: phoneCount) + "5550100")
        let save = app.buttons["Save Changes"]
        for _ in 0..<5 where !save.isHittable { form.swipeUp() }
        save.tap()
        app.buttons["settings.close"].tap()
        XCTAssertEqual(app.descendants(matching: .any)["profile.contact.instagram"].label, "Instagram: evan.test")
        XCTAssertEqual(app.descendants(matching: .any)["profile.contact.snapchat"].label, "Snapchat: evan.snap")
        XCTAssertEqual(app.descendants(matching: .any)["profile.contact.phone"].label, "Phone number: 5550100")
    }
}
