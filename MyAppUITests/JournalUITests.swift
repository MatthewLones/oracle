import XCTest

final class JournalUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Reset-enabled fixtures are confined to Simulator; preserve the physical journal.")
        #endif
    }

    private func launch(_ appearance: String = "--light", reset: Bool = true, fixture: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--snapshot", appearance, "--no-demo-events"] + (reset ? ["--reset-demo"] : [])
        if let fixture { app.launchArguments.append("--capture-fixture-\(fixture)") }
        app.launch()
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 10))
        return app
    }

    func testCurrentDayRequiresReflectionBeforePlayingHistoricalFeed() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--light", "--no-demo-events"]
        app.launch()
        XCTAssertTrue(app.buttons["daily-reflection.begin"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["daily-reflection.begin"].isHittable)
        XCTAssertTrue(app.buttons["home.questions"].isHittable)
        XCTAssertFalse(app.descendants(matching: .any)["video.status.tristan-reflection-2026-12-03"].isHittable)
    }

    func testHomeVerticalFeedShowsEveryReflectionWithOnePostSnapping() {
        let app = launch()
        let heading = app.buttons["home-date"], originalY = heading.frame.minY
        XCTAssertFalse(app.buttons["home-add-media"].exists)
        XCTAssertFalse(app.buttons["home-activity"].exists)
        let posts = ["tristan-reflection-2026-12-03", "jiv-reflection-2026-12-03", "jiv-reflection-2-2026-12-03", "juan-reflection-2026-12-03"]
        for (index, id) in posts.enumerated() {
            let play = app.descendants(matching: .any)["video.status.\(id)"]
            XCTAssertTrue(play.waitForExistence(timeout: 5))
            XCTAssertTrue(play.isHittable, "Every post, including Jiv's second reflection, needs its own feed page.")
            XCTAssertEqual(heading.frame.minY, originalY, accuracy: 1)
            if index == 0 { attach(app, "Home-Reflection-Feed-Light") }
            if index < posts.count - 1 { app.scrollViews["home-feed"].swipeUp(velocity: .fast) }
        }
        XCTAssertFalse(app.buttons["close-viewer"].exists)
    }

    func testHorizontalDatesStayWithTheSamePersonAndSnapBackOnShortDrag() {
        let app = launch()
        let pager = app.descendants(matching: .any)["person-days.tristan-reflection-2026-12-03"]
        XCTAssertTrue(pager.waitForExistence(timeout: 5))
        let first = pager.coordinate(withNormalizedOffset: CGVector(dx: 0.70, dy: 0.35))
        let short = pager.coordinate(withNormalizedOffset: CGVector(dx: 0.59, dy: 0.35))
        first.press(forDuration: 0.05, thenDragTo: short, withVelocity: .slow, thenHoldForDuration: 0.5)
        expectDay(0, in: app)
        XCTAssertTrue(app.buttons["feed-author.tristan"].isHittable)
        pager.swipeLeft(velocity: .fast)
        expectDay(-1, in: app)
        XCTAssertTrue(app.buttons["feed-author.tristan"].isHittable)
        attach(app, "Home-Same-Person-Previous-Day")
        let emptyPager = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "person-days.empty-tristan")).firstMatch
        emptyPager.swipeRight(velocity: .fast)
        expectDay(0, in: app)
        XCTAssertTrue(app.buttons["feed-author.tristan"].isHittable)
        app.scrollViews["home-feed"].swipeUp()
        let next = app.descendants(matching: .any)["video.status.jiv-reflection-2026-12-03"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(next.isHittable)
        expectDay(0, in: app)
    }

    func testSlowDateDragCommitsAndCalendarKeepsHeaderLeading() {
        let app = launch("--dark")
        let header = app.buttons["home-date"], x = header.frame.minX
        let pager = app.descendants(matching: .any)["person-days.tristan-reflection-2026-12-03"]
        let start = pager.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.3))
        let end = pager.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.3))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        expectDay(-1, in: app)
        header.tap(); app.buttons["Today"].tap(); expectDay(0, in: app)
        XCTAssertEqual(header.frame.minX, x, accuracy: 1)
        header.tap(); app.buttons["Choose a Date"].tap()
        let picker = app.datePickers["home-calendar"]
        XCTAssertTrue(picker.waitForExistence(timeout: 3))
        attach(app, "Home-Calendar-Dark")
        picker.buttons["Tuesday, December 1"].tap(); expectDay(-2, in: app)
        XCTAssertEqual(header.frame.minX, x, accuracy: 1)
        attach(app, "Home-Feed-Dark")
    }

    func testInlineAutoplayUsesHoldsWithoutLikesCommentsOrShareControls() {
        let app = launch()
        let id = "tristan-reflection-2026-12-03"
        let status = app.descendants(matching: .any)["video.status.\(id)"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "value == 'Playing'"), evaluatedWith: status)
        waitForExpectations(timeout: 6)
        let media = app.descendants(matching: .any)["person-days.\(id)"]
        media.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).press(forDuration: 0.6)
        XCTAssertEqual(status.value as? String, "Playing")
        XCTAssertFalse(app.buttons["video.play.\(id)"].exists)
        XCTAssertFalse(app.buttons["post.like.\(id)"].exists)
        XCTAssertFalse(app.buttons["post.comments.\(id)"].exists)
        XCTAssertFalse(app.buttons["Share post"].exists)
        XCTAssertTrue(app.buttons["post.reply.\(id)"].exists)
        XCTAssertFalse(app.buttons["close-viewer"].exists)
    }

    func testNewAccountsAreMessageableAndNativeBackWorks() {
        let app = launch()
        app.buttons["tab.messages"].tap(); app.buttons["New message"].tap()
        for id in ["tristan", "jiv", "juan", "brett", "justin", "liam", "matt", "sophie", "talia"] { XCTAssertTrue(app.buttons["compose.person.\(id)"].exists) }
        XCTAssertFalse(app.buttons["Parisa A"].exists)
        app.buttons["compose.person.tristan"].tap()
        let input = app.descendants(matching: .any)["message-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 3)); input.tap(); input.typeText("See you soon!")
        XCTAssertFalse(app.buttons["tab.home"].exists)
        app.buttons["send-message"].tap()
        XCTAssertTrue(app.staticTexts["See you soon!"].waitForExistence(timeout: 3))
        app.buttons["View profile"].tap()
        XCTAssertTrue(app.staticTexts["Tristan"].waitForExistence(timeout: 3))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.24))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.24)))
        XCTAssertTrue(input.waitForExistence(timeout: 3))
        attach(app, "Messages-New-Account")
    }

    func testCaptureToolbarActionAndModeOrder() {
        let app = launch()
        let home = app.buttons["tab.home"]
        let friends = app.buttons["tab.friends"]
        let capture = app.buttons["tab.capture"]
        let messages = app.buttons["tab.messages"]
        let profile = app.buttons["tab.profile"]
        XCTAssertLessThan(home.frame.midX, messages.frame.midX)
        XCTAssertLessThan(messages.frame.midX, capture.frame.midX)
        XCTAssertLessThan(capture.frame.midX, friends.frame.midX)
        XCTAssertLessThan(friends.frame.midX, profile.frame.midX)
        XCTAssertFalse(app.buttons["tab.library"].exists)
        messages.tap()
        capture.tap()
        XCTAssertTrue(app.buttons["capture-mode.record"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["capture-mode.record"].isSelected)
        let modes = ["library", "photo", "record", "audio", "note"].map { app.buttons["capture-mode.\($0)"] }
        for pair in zip(modes, modes.dropFirst()) {
            XCTAssertLessThan(pair.0.frame.midX, pair.1.frame.midX)
        }
        attach(app, "Capture-Default-Record")
        app.buttons["close-capture"].tap()
        XCTAssertTrue(messages.waitForExistence(timeout: 3))
        XCTAssertTrue(messages.isSelected)
        XCTAssertTrue(app.staticTexts["Messages"].exists)
        home.tap()
        app.buttons["tab.capture"].tap()
        XCTAssertTrue(app.buttons["capture-mode.record"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["capture-mode.record"].isSelected)
        app.buttons["capture-mode.note"].tap()
        let done = app.buttons["save-note"]
        let close = app.buttons["close-capture"]
        XCTAssertTrue(done.isHittable)
        XCTAssertTrue(close.isHittable)
        XCTAssertGreaterThan(done.frame.minY, app.frame.minY + 40)
        XCTAssertGreaterThan(close.frame.minY, app.frame.minY + 40)
        attach(app, "Capture-Note-Safe-Area")
        close.tap()
    }

    func testLibraryImportAndTitleBodyNotesPersistOnce() throws {
        let app = launch()
        app.buttons["tab.capture"].tap()
        XCTAssertTrue(app.buttons["capture-mode.photo"].waitForExistence(timeout: 5))
        for mode in ["record", "audio", "photo", "library", "note"] {
            XCTAssertTrue(app.buttons["capture-mode.\(mode)"].exists)
        }
        app.buttons["capture-mode.record"].tap()
        XCTAssertTrue(app.buttons["camera-shutter"].exists)
        app.buttons["capture-mode.audio"].tap()
        XCTAssertTrue(app.buttons["audio-record"].exists)
        attach(app, "Capture-Audio-Waveform")
        app.buttons["capture-mode.library"].tap()
        let libraryPhoto = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        let libraryLoaded = libraryPhoto.waitForExistence(timeout: 30)
        XCTAssertTrue(libraryLoaded)
        let privacyNotice = app.buttons["OK"]
        if privacyNotice.waitForExistence(timeout: 3) { privacyNotice.tap() }
        let privacyBanner = app.otherElements["PXGSingleViewContainerView_AX"].firstMatch
        if privacyBanner.exists, privacyBanner.buttons["Close"].firstMatch.exists {
            privacyBanner.buttons["Close"].firstMatch.tap()
        }
        attach(app, "Capture-Library")
        // The first native thumbnail crosses the picker's clipped top edge.
        // Tap its visible lower portion rather than its offscreen AX hit point.
        libraryPhoto.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()
        let add = app.navigationBars["Photos"].buttons["Add"]
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        add.tap()
        commitDraft(app)
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: app.buttons["tab.capture"])
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 10), .completed)
        app.buttons["tab.capture"].tap()
        XCTAssertTrue(app.buttons["capture-mode.note"].waitForExistence(timeout: 3))
        app.buttons["capture-mode.note"].tap()
        let note = app.textViews["capture-note"]
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        note.tap()
        note.typeText("A little note from today.\nA body paragraph beneath the title.")
        XCTAssertFalse(app.buttons["note-font-size"].exists)
        XCTAssertFalse(app.buttons["note-background"].exists)
        attach(app, "Capture-Note")
        app.buttons["save-note"].tap()
        commitDraft(app)
        XCTAssertTrue(app.buttons["home-date"].waitForExistence(timeout: 5))
        showOwnPost(app)
        XCTAssertFalse(app.buttons["close-viewer"].exists)
        attach(app, "Capture-Saved-Note")
        app.buttons["tab.capture"].tap()
        XCTAssertTrue(app.buttons["capture-mode.note"].waitForExistence(timeout: 3))
        app.buttons["capture-mode.note"].tap()
        note.tap()
        note.typeText("Another thought, saved by swiping away.")
        app.buttons["hide-note-keyboard"].tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.075))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.94)))
        XCTAssertTrue(app.buttons["home-date"].waitForExistence(timeout: 5))
        app.terminate()
        let restored = launch(reset: false)
        restored.buttons["tab.capture"].tap()
        XCTAssertTrue(restored.buttons["capture-mode.note"].waitForExistence(timeout: 5))
        restored.buttons["capture-mode.note"].tap()
        XCTAssertEqual(restored.textViews["capture-note"].value as? String, "Another thought, saved by swiping away.")
        restored.buttons["save-note"].tap()
        commitDraft(restored)
        XCTAssertTrue(restored.buttons["home-date"].waitForExistence(timeout: 5))
        showOwnPost(restored)
        XCTAssertFalse(restored.buttons["close-viewer"].exists)

    }

    func testPhotoReviewRetakesBeforeClosingAndSavesOnce() {
        let app = launch(fixture: "photo")
        app.buttons["tab.capture"].tap()
        let save = app.buttons["save-camera-capture"]
        let close = app.buttons["close-capture"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        XCTAssertEqual(close.label, "Retake capture")
        attach(app, "Capture-Photo-Review-Fixture")
        close.tap()
        XCTAssertTrue(app.buttons["camera-shutter"].waitForExistence(timeout: 5))
        XCTAssertFalse(save.exists)
        XCTAssertEqual(close.label, "Close capture")
        close.tap()
        XCTAssertTrue(app.buttons["tab.capture"].waitForExistence(timeout: 3))
        app.buttons["tab.capture"].tap()
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        save.tap()
        commitDraft(app)
        XCTAssertTrue(app.scrollViews["home-feed"].waitForExistence(timeout: 5))
        showOwnPost(app)
        XCTAssertFalse(app.buttons["close-viewer"].exists)

    }

    func testVideoReviewTimelineScrubsPlaysAndSaves() {
        let app = launch(fixture: "video")
        app.buttons["tab.capture"].tap()
        let timeline = app.descendants(matching: .any).matching(identifier: "video-timeline").firstMatch
        XCTAssertTrue(timeline.waitForExistence(timeout: 12))
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "of 6 seconds"), object: timeline)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 8), .completed)
        timeline.swipeLeft(velocity: .slow)
        let scrubbed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "NOT (value BEGINSWITH %@)", "0 of"), object: timeline)
        XCTAssertEqual(XCTWaiter.wait(for: [scrubbed], timeout: 4), .completed)
        app.buttons["preview-video"].tap()
        XCTAssertEqual(app.buttons["preview-video"].label, "Pause video")
        attach(app, "Capture-Video-Review-Fixture")
        app.buttons["save-camera-capture"].tap()
        commitDraft(app)
        XCTAssertTrue(app.scrollViews["home-feed"].waitForExistence(timeout: 5))
        showOwnPost(app)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "video.status.")).firstMatch.exists)
        XCTAssertFalse(app.buttons["close-viewer"].exists)

    }

    func testAudioReviewCanPreviewDiscardAndSave() {
        let app = launch(fixture: "audio")
        app.buttons["tab.capture"].tap()
        let preview = app.buttons["preview-audio"]
        XCTAssertTrue(preview.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["discard-audio"].isHittable)
        XCTAssertTrue(app.buttons["save-audio"].isHittable)
        preview.tap()
        XCTAssertEqual(preview.label, "Pause recording")
        let progressing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", "00:00"),
                                                    object: app.staticTexts["audio-elapsed"])
        XCTAssertEqual(XCTWaiter.wait(for: [progressing], timeout: 4), .completed)
        attach(app, "Capture-Audio-Review-Fixture")
        app.buttons["discard-audio"].tap()
        XCTAssertTrue(app.buttons["audio-record"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["save-audio"].exists)
        app.buttons["close-capture"].tap()
        app.buttons["tab.capture"].tap()
        XCTAssertTrue(app.buttons["save-audio"].waitForExistence(timeout: 8))
        app.buttons["save-audio"].tap()
        commitDraft(app)
        XCTAssertTrue(app.scrollViews["home-feed"].waitForExistence(timeout: 5))
        showOwnPost(app)
        print("AUDIO-DIAGNOSTICS \(app.scrollViews["home-feed"].value ?? "nil")")
        XCTAssertTrue(app.buttons["play-audio"].waitForExistence(timeout: 5))

    }

    func testNoteDraftSurvivesModeChangesAndRapidDismissal() {
        let app = launch()
        app.buttons["tab.capture"].tap()
        XCTAssertTrue(app.buttons["capture-mode.note"].waitForExistence(timeout: 5))
        app.buttons["capture-mode.note"].tap()
        let note = app.textViews["capture-note"]
        note.tap()
        note.typeText("Keep this thought.\nEven when I change modes.")
        XCTAssertFalse(app.buttons["note-background"].exists)
        XCTAssertFalse(app.buttons["note-font-size"].exists)
        app.buttons["hide-note-keyboard"].tap()
        app.buttons["capture-mode.photo"].tap()
        app.buttons["capture-mode.note"].tap()
        XCTAssertEqual(note.value as? String, "Keep this thought.\nEven when I change modes.")
        attach(app, "Capture-Note-Light")
        app.buttons["close-capture"].tap()
        XCTAssertTrue(app.buttons["tab.capture"].waitForExistence(timeout: 5))
        app.buttons["tab.capture"].tap()
        XCTAssertTrue(app.buttons["capture-mode.note"].waitForExistence(timeout: 5))
        app.buttons["capture-mode.note"].tap()
        XCTAssertEqual(note.value as? String, "Keep this thought.\nEven when I change modes.")
        app.buttons["save-note"].tap()
        commitDraft(app)
        XCTAssertTrue(app.buttons["home-date"].waitForExistence(timeout: 5))
        showOwnPost(app)
        attach(app, "Capture-Saved-Note-Light")
        app.terminate()
        let dark = launch("--dark", reset: false)
        showOwnPost(dark)
        XCTAssertFalse(dark.buttons["close-viewer"].exists)
        attach(dark, "Capture-Saved-Note-Dark")

    }

    func testCaptureModesSwipeAndDismissWithoutBlockingToolbar() {
        let app = launch()
        for _ in 0..<3 {
            app.buttons["tab.capture"].tap()
            XCTAssertTrue(app.buttons["capture-mode.record"].waitForExistence(timeout: 5))
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.45))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45))
            start.press(forDuration: 0.05, thenDragTo: end)
            XCTAssertTrue(app.buttons["capture-mode.audio"].isSelected)
            let audioY = app.buttons["audio-record"].frame.midY
            app.buttons["capture-mode.record"].tap()
            XCTAssertEqual(app.buttons["camera-shutter"].frame.midY, audioY, accuracy: 3)
            XCTAssertFalse(app.staticTexts["Double tap to flip"].exists)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.075))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            XCTAssertTrue(app.buttons["tab.messages"].waitForExistence(timeout: 5))
            app.buttons["tab.messages"].tap()
            XCTAssertTrue(app.staticTexts["Messages"].waitForExistence(timeout: 5))
        }
    }

    private func commitDraft(_ app: XCUIApplication) {
        let publish = app.buttons["composer.publish"]
        XCTAssertTrue(publish.waitForExistence(timeout: 8), "Capture must wait for an explicit publication decision.")
        XCTAssertTrue(publish.isHittable)
        publish.tap()
        XCTAssertTrue(publish.waitForNonExistence(timeout: 8))
    }

    private func showOwnPost(_ app: XCUIApplication) {
        let feed = app.scrollViews["home-feed"]
        for _ in 0..<18 {
            // A following page's tiny visible header can already be hittable
            // while the previous source still owns playback. Wait for Evan's
            // complete header to settle at this page's top before using menus
            // or asserting active-only audio/video controls.
            if waitForSettledAuthor("evan", in: app, timeout: 1.2) {
                if app.buttons["home-date"].label != "Dec 3" {
                    app.buttons["home-date"].tap()
                    app.buttons["Today"].tap()
                    expectDay(0, in: app)
                    XCTAssertTrue(waitForSettledAuthor("evan", in: app, timeout: 5),
                                  "The selected day must finish replacing and anchoring Evan's page.")
                }
                return
            }
            feed.swipeUp()
        }
        let frames = app.buttons.matching(identifier: "feed-author.evan").allElementsBoundByIndex.map(\.frame)
        XCTFail("Could not settle Evan at the top of the feed. Author frames: \(frames); feed: \(feed.frame)")
    }

    private func waitForSettledAuthor(_ personID: String, in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let feed = app.scrollViews["home-feed"]
            guard feed.exists else { return false }
            let viewport = feed.frame
            let authors = app.buttons.matching(identifier: "feed-author." + personID).allElementsBoundByIndex
            guard let author = authors.first(where: { element in
                let frame = element.frame
                return frame.width > 0 && frame.height >= 24 && frame.minY.isFinite
                    && frame.minY >= viewport.minY - 2 && frame.minY <= viewport.minY + 40
                    && frame.maxY <= viewport.maxY
            }) else { return false }
            return author.isHittable
        }, object: nil)
        return XCTWaiter.wait(for: [settled], timeout: timeout) == .completed
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func expectDay(_ offset: Int, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let anchor = ISO8601DateFormatter().date(from: "2026-12-03T17:00:00Z")!
        let date = Calendar.current.date(byAdding: .day, value: offset, to: anchor)!
        let label = date.formatted(.dateTime.month(.abbreviated).day())
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: app.buttons["home-date"])
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed, "Expected \(label).", file: file, line: line)
    }
}
