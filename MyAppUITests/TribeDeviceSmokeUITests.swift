import XCTest

/// Opt-in, physical-only smoke coverage. Launches with NO reset, demo, fixture,
/// date, appearance or preference arguments. The lead must take fresh container
/// backups and compare records/media/preferences before and after this suite.
final class TribeDeviceSmokeUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        #if targetEnvironment(simulator)
        throw XCTSkip("Physical smoke is separate from Simulator fixture coverage.")
        #else
        guard ProcessInfo.processInfo.environment["TRIBE_RUN_DEVICE_SMOKE"] == "1" else {
            throw XCTSkip("Set TRIBE_RUN_DEVICE_SMOKE=1 only after a fresh phone-data backup.")
        }
        #endif
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.evanjohnstone.myapp")
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 12))
        return app
    }

    func testHomeAndQuestionCategoriesCanBeReadWithoutAnswering() throws {
        let app = launch()
        let locked = app.buttons["daily-reflection.begin"].exists
        note(locked
             ? "Daily gate is locked. No reflection is fabricated; feed playback is not exercised."
             : "An existing daily reflection already unlocks Home; no recording is created.")
        app.buttons["home.questions"].tap()
        let close = app.buttons["questions.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        let people = app.buttons["questions.category.People"]
        reveal(people, in: verticalSurface(app), app: app)
        people.tap()
        XCTAssertTrue(close.exists)
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "questions.card."))
        XCTAssertGreaterThan(cards.count, 0, "The selected category must expose its question cards.")
        note("Read the People category; \(cards.count) currently exposed question card(s). No card, answer or draft was opened.")
        close.tap()
        XCTAssertTrue(app.buttons["home.questions"].waitForExistence(timeout: 5))
        if locked { XCTAssertTrue(app.buttons["daily-reflection.begin"].exists) }
    }

    func testMapScrubAndManualPickerCancelDoNotSaveLocation() throws {
        let app = launch()
        showTribe(app, section: "map")
        let scrub = any(app, identifier: "map.zoom.scrubber")
        XCTAssertTrue(scrub.waitForExistence(timeout: 8))
        let before = scrub.value as? String
        let scrubReachable = visible(scrub, in: app.frame)
        XCTAssertTrue(scrubReachable, "The existing map scrubber must be reachable at the phone's current layout.")
        guard scrubReachable else { return }
        let point = scrub.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        point.press(forDuration: 0.05, thenDragTo: point.withOffset(CGVector(dx: 0, dy: -50)),
                    withVelocity: .slow, thenHoldForDuration: 0.15)
        XCTAssertTrue(wait { (scrub.value as? String) != before }, "A real right-edge drag should change the transient map zoom.")
        let manual = app.buttons["map.manual"]
        manual.tap()
        let use = app.buttons["map.manual.save"]
        XCTAssertTrue(use.waitForExistence(timeout: 6))
        let name = app.textFields["map.manual.name"].value as? String ?? ""
        note("Inspected the existing manual location name (\(name.isEmpty ? "blank" : "present")); did not edit or save it.")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(manual.waitForExistence(timeout: 6))
        XCTAssertFalse(use.exists)
        XCTAssertTrue(app.buttons["map.device"].exists)
        note("Device-location sharing was not toggled. Map camera movement is transient.")
    }

    func testExistingEventAndCalendarCanBeInspectedWithoutRSVPOrSave() throws {
        let app = launch()
        showTribe(app, section: "events")
        var card = eventCards(app).firstMatch
        if !card.waitForExistence(timeout: 3) {
            if app.buttons["Going"].exists { app.buttons["Going"].tap() }
            card = eventCards(app).firstMatch
        }
        if !card.waitForExistence(timeout: 2) {
            if app.buttons["Past"].exists { app.buttons["Past"].tap() }
            card = eventCards(app).firstMatch
        }
        guard card.waitForExistence(timeout: 3) else {
            throw XCTSkip("No existing accessible event is available. No event was created for this smoke test.")
        }
        reveal(card, in: verticalSurface(app), app: app)
        card.tap()
        let going = app.buttons["event.rsvp.going"]
        let notGoing = app.buttons["event.rsvp.notgoing"]
        XCTAssertTrue(going.waitForExistence(timeout: 6))
        reveal(going, in: verticalSurface(app), app: app)
        XCTAssertTrue(notGoing.exists)
        let goingWasSelected = going.isSelected
        let notGoingWasSelected = notGoing.isSelected
        let calendar = app.buttons["event.calendar"]
        reveal(calendar, in: verticalSurface(app), app: app)
        calendar.tap()
        if permissionPromptIsPresent(app) {
            note("Calendar presented a permission prompt; the app is terminated without choosing a permission response.")
            app.terminate()
            throw XCTSkip("Calendar permission cannot be changed in a preservation smoke run.")
        }
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 8))
        cancel.tap()
        let discard = app.buttons["Discard Changes"]
        if discard.waitForExistence(timeout: 2) { discard.tap() }
        XCTAssertTrue(calendar.waitForExistence(timeout: 6))
        XCTAssertEqual(going.isSelected, goingWasSelected)
        XCTAssertEqual(notGoing.isSelected, notGoingWasSelected)
        note("Read an existing event and cancelled the native calendar editor. No RSVP or calendar Add/Save action was touched.")
        back(app)
        XCTAssertTrue(app.buttons["events.new"].waitForExistence(timeout: 5))
    }

    func testOwnBookChapterSourceAndTimelineAreReadOnly() throws {
        let app = launch()
        app.buttons["tab.profile"].tap()
        XCTAssertTrue(app.buttons["profile.share"].waitForExistence(timeout: 6))
        try visitExistingBookAndSource(app)
        let timeline = app.sliders["profile.timeline.scrubber"]
        if timeline.exists {
            reveal(timeline, in: verticalSurface(app), app: app)
            if timeline.isEnabled { timeline.adjust(toNormalizedSliderPosition: 0.6) }
            let source = app.buttons["profile.timeline.source"]
            if source.exists {
                reveal(source, in: verticalSurface(app), app: app)
                source.tap()
                XCTAssertTrue(app.navigationBars["Original source"].waitForExistence(timeout: 8))
                app.buttons["Done"].tap()
                XCTAssertTrue(app.buttons["profile-book"].waitForExistence(timeout: 5))
            }
        } else {
            note("No timeline scrubber exists for the current own-profile content; no milestone or post was fabricated.")
        }
        note("Own book, chapter and original source were navigated without editing profile, media or dates.")
    }

    func testTribeMemberProfileAndMembershipCanBeReadWithoutChanges() throws {
        let app = launch()
        showTribe(app, section: "tribes")
        let scroll = app.scrollViews["friends.circles"]
        let member = app.buttons.matching(identifier: "friends.member.tristan").firstMatch
        guard member.exists else {
            throw XCTSkip("Tristan is absent from the current tribes; existing membership is left unchanged.")
        }
        let memberReachable = revealIfPossible(member, in: scroll, app: app)
        XCTAssertTrue(memberReachable, "The existing tribe member must be reachable.")
        guard memberReachable else { return }
        member.tap()
        XCTAssertTrue(app.buttons["profile-book"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["profile.share"].exists)
        let manage = app.buttons["profile.tribes"]
        if manage.exists {
            reveal(manage, in: verticalSurface(app), app: app)
            manage.tap()
            let done = app.buttons["Done"]
            XCTAssertTrue(done.waitForExistence(timeout: 5))
            let levels = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tribes.membership.main."))
            XCTAssertGreaterThan(levels.count, 0)
            note("Inspected tribe membership. No main-level button or group toggle was touched.")
            done.tap()
        } else {
            note("The current profile does not expose tribe management; no relationship was created.")
        }
        try visitExistingBookAndSource(app)
        back(app)
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
    }

    func testOracleCanBeInspectedWithoutChangingAQueryOrDecision() throws {
        // Opening an already-running thinking stage completes its search.
        // The lead may enable this only after inspecting the fresh backup and
        // confirming the saved stage is compose/review/results, not thinking.
        guard ProcessInfo.processInfo.environment["TRIBE_DEVICE_ORACLE_INSPECT_SAFE"] == "1" else {
            throw XCTSkip("Oracle inspection requires a fresh-backup audit that no thinking task is pending.")
        }
        let app = launch()
        showDiscovery(app)
        let overview = app.scrollViews["discovery.home.scroll"]
        overview.swipeUp(velocity: .fast)
        let orb = app.buttons["discovery.start"]
        reveal(orb, in: overview, app: app)
        orb.tap()
        let close = app.buttons["discovery.drawer.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        let prompt = any(app, identifier: "discovery.prompt")
        if prompt.exists {
            let existing = prompt.value as? String ?? ""
            let placeholder = prompt.placeholderValue ?? ""
            note(existing.isEmpty || existing == placeholder
                 ? "Oracle has an empty draft. Typed review is intentionally omitted because there is no UI route to restore its original compose stage."
                 : "Oracle contains an existing query. It was read without typing, clearing, reviewing or submitting.")
            XCTAssertTrue(app.buttons["oracle.voice"].exists)
        } else {
            XCTAssertTrue(app.scrollViews["oracle.results"].exists || app.buttons["oracle.new-search"].exists)
            note("Oracle has existing results. No candidate, New search, Pass or Approve action was touched.")
        }
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 6))
    }

    func testAuditedWrappedGiftCanBeClosedWithoutRevealingIt() throws {
        // UI does not expose the first offer's revealed flag. Opening an
        // already-revealed offer immediately advances its viewing counter.
        // The lead must audit this exact first ready ID in the fresh backup.
        guard let auditedID = ProcessInfo.processInfo.environment["TRIBE_DEVICE_WRAPPED_READY_ID"], !auditedID.isEmpty else {
            throw XCTSkip("No first-ready unrevealed offer was certified from the fresh backup; existing viewing counters are not risked.")
        }
        let app = launch()
        showDiscovery(app)
        let ready = app.buttons["discovery.pile.ready"]
        guard ready.waitForExistence(timeout: 5) else {
            throw XCTSkip("There is no ready offer to inspect.")
        }
        let countBefore = ready.value as? String
        note("Lead-certified first ready offer: \(auditedID). This test never taps Unwrap.")
        ready.tap()
        XCTAssertTrue(app.buttons["discovery.unwrap"].waitForExistence(timeout: 6),
                      "The lead-certified offer must still be wrapped; no viewing progression is authorized.")
        XCTAssertFalse(app.buttons["discovery.profile.message"].exists)
        app.buttons["discovery.drawer.close"].tap()
        XCTAssertTrue(ready.waitForExistence(timeout: 6))
        XCTAssertEqual(ready.value as? String, countBefore)
        note("A wrapped gift was opened and closed without revealing it. Lead must verify the original entry counters in the post-smoke container comparison.")
    }

    func testRealCameraRecordingCanBeRetakenWithoutPublishing() throws {
        let app = launch()
        app.buttons["tab.capture"].tap()
        let shutter = app.buttons["camera-shutter"]
        guard shutter.waitForExistence(timeout: 10), !permissionPromptIsPresent(app) else {
            note("Camera/microphone permission or hardware availability blocks read-only capture. No permission response is chosen.")
            app.terminate()
            throw XCTSkip("Physical capture requires existing camera/microphone authorization.")
        }
        XCTAssertFalse(app.buttons["save-camera-capture"].exists)
        shutter.tap()
        let recording = any(app, identifier: "camera-recording-state")
        guard recording.waitForExistence(timeout: 8), !permissionPromptIsPresent(app) else {
            app.terminate()
            throw XCTSkip("Recording could not begin with existing permissions. No record was published.")
        }
        let started = Date()
        XCTAssertTrue(wait(timeout: 4) { Date().timeIntervalSince(started) >= 1.2 })
        shutter.tap()
        let review = app.buttons["save-camera-capture"]
        XCTAssertTrue(review.waitForExistence(timeout: 18))
        XCTAssertFalse(app.buttons["composer.publish"].exists)
        let close = app.buttons["close-capture"]
        XCTAssertEqual(close.label, "Retake capture")
        close.tap()
        XCTAssertTrue(review.waitForNonExistence(timeout: 8))
        XCTAssertTrue(shutter.waitForExistence(timeout: 8))
        XCTAssertEqual(close.label, "Close capture")
        close.tap()
        XCTAssertTrue(app.buttons["tab.capture"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["composer.publish"].exists)
        note("Created a short real temporary recording, then Retake discarded that new temporary capture. Save/Add-to-day/publish was never touched. Existing drafts and recordings must match the lead's container baseline.")
    }

    private func visitExistingBookAndSource(_ app: XCUIApplication) throws {
        let cover = app.buttons["profile-book"]
        reveal(cover, in: verticalSurface(app), app: app)
        cover.tap()
        let contents = app.scrollViews["book-transcripts"]
        XCTAssertTrue(contents.waitForExistence(timeout: 6))
        let chapter = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "book.chapter.")).firstMatch
        guard revealIfPossible(chapter, in: contents, app: app) else {
            back(app)
            throw XCTSkip("This profile has no existing shared chapter; no content is generated for smoke coverage.")
        }
        chapter.tap()
        let reader = app.scrollViews["book.chapter.reader"]
        XCTAssertTrue(reader.waitForExistence(timeout: 6))
        let source = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "book.source.")).firstMatch
        guard revealIfPossible(source, in: reader, app: app) else {
            back(app); back(app)
            throw XCTSkip("The current chapter has no accessible existing source.")
        }
        source.tap()
        XCTAssertTrue(app.navigationBars["Original source"].waitForExistence(timeout: 10))
        if app.staticTexts["Source unavailable"].exists {
            note("The existing source is unavailable; inspected the graceful missing-source screen without replacing it.")
        }
        app.buttons["Done"].tap()
        XCTAssertTrue(reader.waitForExistence(timeout: 6))
        back(app)
        XCTAssertTrue(contents.waitForExistence(timeout: 6))
        back(app)
        XCTAssertTrue(cover.waitForExistence(timeout: 6))
    }

    private func showTribe(_ app: XCUIApplication, section: String) {
        app.buttons["tab.friends"].tap()
        let tribe = app.buttons["friends.page.0"]
        if tribe.exists { tribe.tap() }
        let segment = app.buttons["tribe.section." + section]
        XCTAssertTrue(segment.waitForExistence(timeout: 8))
        segment.tap()
    }

    private func showDiscovery(_ app: XCUIApplication) {
        app.buttons["tab.friends"].tap()
        app.buttons["friends.page.1"].tap()
        XCTAssertTrue(app.scrollViews["discovery.home.scroll"].waitForExistence(timeout: 6))
    }

    private func eventCards(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "events.open."))
    }

    private func any(_ app: XCUIApplication, identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func verticalSurface(_ app: XCUIApplication) -> XCUIElement {
        let scrolls = app.scrollViews.allElementsBoundByIndex
        if let scroll = scrolls.first(where: { $0.identifier != "home-feed" && $0.frame.height > 150 && $0.frame.intersects(app.frame) }) {
            return scroll
        }
        if app.collectionViews.firstMatch.exists { return app.collectionViews.firstMatch }
        if app.tables.firstMatch.exists { return app.tables.firstMatch }
        return app.scrollViews.firstMatch
    }

    private func back(_ app: XCUIApplication) {
        let native = app.buttons["BackButton"]
        if native.exists { native.tap() }
        else { app.navigationBars.buttons.element(boundBy: 0).tap() }
    }

    private func permissionPromptIsPresent(_ app: XCUIApplication) -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for application in [app, springboard] {
            for alert in application.alerts.allElementsBoundByIndex {
                if alert.buttons["Allow"].exists || alert.buttons["Don't Allow"].exists || alert.buttons["Don’t Allow"].exists || alert.buttons["OK"].exists {
                    return true
                }
            }
        }
        return false
    }

    private func wait(timeout: TimeInterval = 6, _ condition: @escaping () -> Bool) -> Bool {
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)], timeout: timeout) == .completed
    }

    private func visible(_ target: XCUIElement, in viewport: CGRect) -> Bool {
        guard target.exists else { return false }
        let frame = target.frame
        guard frame.width > 0, frame.height > 0, frame.minX.isFinite, frame.minY.isFinite else { return false }
        let overlap = frame.intersection(viewport)
        guard !overlap.isNull, overlap.height >= min(44, frame.height * 0.55), viewport.contains(CGPoint(x: frame.midX, y: frame.midY)) else { return false }
        return target.isHittable
    }

    private func reveal(_ target: XCUIElement, in scroll: XCUIElement, app: XCUIApplication) {
        XCTAssertTrue(revealIfPossible(target, in: scroll, app: app),
                      "Read-only target \(target.identifier) was not reachable at \(target.exists ? target.frame : .zero).")
    }

    private func revealIfPossible(_ target: XCUIElement, in scroll: XCUIElement, app: XCUIApplication) -> Bool {
        guard scroll.waitForExistence(timeout: 5) else { return false }
        for attempt in 0..<18 {
            var viewport = scroll.frame.intersection(app.frame).insetBy(dx: 4, dy: 8)
            for bar in app.navigationBars.allElementsBoundByIndex where bar.exists {
                let frame = bar.frame
                if frame.intersects(viewport), frame.maxY < viewport.maxY {
                    let lower = max(viewport.minY, frame.maxY)
                    viewport = CGRect(x: viewport.minX, y: lower, width: viewport.width, height: viewport.maxY - lower)
                }
            }
            guard viewport.width > 30, viewport.height > 50 else { return false }
            if visible(target, in: viewport) { return true }
            let movement: CGFloat
            if target.exists, target.frame.width > 0, target.frame.height > 0, target.frame.minY.isFinite {
                let distance = max(-viewport.height * 0.42, min(viewport.height * 0.42, viewport.midY - target.frame.midY))
                movement = abs(distance) < 10 ? -24 : distance
            } else {
                movement = viewport.height * (attempt < 12 ? -0.42 : 0.42)
            }
            let startY = movement < 0 ? viewport.maxY - viewport.height * 0.2 : viewport.minY + viewport.height * 0.2
            let start = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: viewport.maxX - 7, dy: startY))
            start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: movement)),
                        withVelocity: .fast, thenHoldForDuration: 0.1)
        }
        return false
    }

    private func note(_ text: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = "Device smoke coverage and preservation"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
