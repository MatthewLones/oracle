import XCTest

/// Exercises physical gesture/composer wiring in the normal app UI. These
/// fixture launches must never run against the user's installed phone data.
final class TribeInteractionUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Reset-enabled interaction fixtures belong only on Simulator.")
        #endif
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-demo", "--snapshot", "--light"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 10))
        return app
    }

    func testNewEventEditorCreatesOnePersistentPlan() {
        let app = launch()
        showEvents(app)
        app.buttons["events.new"].tap()
        let title = app.textFields["event.editor.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let save = app.buttons["event.editor.save"]
        XCTAssertFalse(save.isEnabled, "A blank event must not be published.")
        title.tap(); title.typeText("A walk with the crew")
        let place = app.textFields["event.editor.place"]
        reveal(place, in: formSurface(app), app: app)
        place.tap(); place.typeText("The waterfront")
        let details = any(app, identifier: "event.editor.details")
        reveal(details, in: formSurface(app), app: app)
        details.tap(); details.typeText("Bring a warm drink and a story.")
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 8))

        let card = eventCard(app, title: "A walk with the crew")
        reveal(card, in: eventList(app), app: app)
        let identifier = card.identifier
        XCTAssertTrue(identifier.hasPrefix("events.open."))
        card.tap()
        XCTAssertTrue(app.buttons["event.edit"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["A walk with the crew"].exists)
        XCTAssertTrue(app.staticTexts["The waterfront"].exists)
        let description = app.staticTexts["Bring a warm drink and a story."]
        reveal(description, in: app.scrollViews.firstMatch, app: app)
        XCTAssertTrue(description.exists)
        app.terminate()

        app.launchArguments = ["--snapshot", "--light"]
        app.launch()
        showEvents(app)
        let restored = app.buttons[identifier]
        reveal(restored, in: eventList(app), app: app)
        XCTAssertEqual(app.buttons.matching(identifier: identifier).count, 1)
        restored.tap()
        XCTAssertTrue(app.buttons["event.edit"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["A walk with the crew"].exists)
    }

    func testCapturedEventProposalLinksItsRecordingToThePlan() {
        let app = launch(["--capture-fixture-video"])
        openCapturedDraft(app)
        let purpose = app.buttons["composer.purpose.eventProposal"]
        reveal(purpose, in: composerSurface(app), app: app)
        purpose.tap()
        let publish = app.buttons["composer.publish"]
        XCTAssertFalse(publish.isEnabled)
        let title = app.textFields["composer.event.title"]
        reveal(title, in: composerSurface(app), app: app)
        title.tap(); title.typeText("A picnic from a recording")
        XCTAssertTrue(publish.isEnabled)
        XCTAssertEqual(publish.label, "Share event")
        publish.tap()
        XCTAssertTrue(publish.waitForNonExistence(timeout: 8))

        showEvents(app)
        let card = eventCard(app, title: "A picnic from a recording")
        reveal(card, in: eventList(app), app: app)
        let identifier = card.identifier
        card.tap()
        let recording = publicationMemory(app)
        reveal(recording, in: app.scrollViews.firstMatch, app: app)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "event.post.publication-")).count, 1)
        recording.tap()
        XCTAssertTrue(app.navigationBars["Original source"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Done"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["event.calendar"].waitForExistence(timeout: 5))
        app.terminate()

        app.launchArguments = ["--snapshot", "--light"]
        app.launch()
        showEvents(app)
        let restored = app.buttons[identifier]
        reveal(restored, in: eventList(app), app: app)
        restored.tap()
        let restoredRecording = publicationMemory(app)
        reveal(restoredRecording, in: app.scrollViews.firstMatch, app: app)
        XCTAssertTrue(restoredRecording.exists)
    }

    func testNoteTaggedToPastEventOpensFromItsMemories() {
        let app = launch(["--capture-fixture-photo"])
        openCapturedDraft(app)
        let note = app.buttons["composer.purpose.note"]
        reveal(note, in: composerSurface(app), app: app)
        note.tap()
        let eventPicker = any(app, identifier: "composer.event.tag")
        reveal(eventPicker, in: composerSurface(app), app: app)
        eventPicker.tap()
        let pastChoice = app.buttons["Sunday coffee & a catch-up"]
        XCTAssertTrue(pastChoice.waitForExistence(timeout: 5))
        pastChoice.tap()
        XCTAssertTrue(eventPicker.label.contains("Sunday coffee") || (eventPicker.value as? String ?? "").contains("Sunday coffee"))
        let publish = app.buttons["composer.publish"]
        XCTAssertEqual(publish.label, "Share post")
        publish.tap()
        XCTAssertTrue(publish.waitForNonExistence(timeout: 8))

        showEvents(app)
        let past = app.segmentedControls["events.section"].buttons["Past"]
        if past.exists { past.tap() } else { app.buttons["Past"].tap() }
        let event = app.buttons["events.open.tribe-event-demo-coffee"]
        reveal(event, in: eventList(app), app: app)
        event.tap()
        let memory = publicationMemory(app)
        reveal(memory, in: app.scrollViews.firstMatch, app: app)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "event.post.publication-")).count, 1)
        memory.tap()
        XCTAssertTrue(app.navigationBars["Original source"].waitForExistence(timeout: 8))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["event.calendar"].waitForExistence(timeout: 5))
    }

    func testSummaryHandlePersistsHeightAndVideoTapCollapsesThenPauses() {
        let app = launch(["--no-demo-events"])
        let postID = "tristan-reflection-2026-12-03"
        let drawerID = "summary.drawer." + postID
        let drawer = any(app, identifier: drawerID)
        let status = any(app, identifier: "video.status." + postID)
        XCTAssertTrue(drawer.waitForExistence(timeout: 10))
        XCTAssertTrue(wait { (status.value as? String) == "Playing" })
        let originalHeight = drawer.frame.height
        dragSummaryHandle(app, drawer: drawer, distance: 35)
        if abs(drawer.frame.height - originalHeight) < 15 {
            dragSummaryHandle(app, drawer: drawer, distance: -55)
        }
        XCTAssertTrue(wait { abs(drawer.frame.height - originalHeight) >= 15 },
                      "The acquired handle should change preview height without paging the reel.")
        let resizedHeight = drawer.frame.height
        XCTAssertTrue(app.buttons["feed-author.tristan"].exists)
        XCTAssertTrue(wait { (status.value as? String) == "Playing" })
        app.terminate()

        app.launchArguments = ["--snapshot", "--light", "--no-demo-events"]
        app.launch()
        let restoredDrawer = any(app, identifier: drawerID)
        let restoredStatus = any(app, identifier: "video.status." + postID)
        XCTAssertTrue(restoredDrawer.waitForExistence(timeout: 10))
        XCTAssertTrue(wait { abs(restoredDrawer.frame.height - resizedHeight) <= 5 },
                      "The chosen preview height should survive a relaunch at the same viewport size.")
        XCTAssertTrue(wait { (restoredStatus.value as? String) == "Playing" })
        let media = any(app, identifier: "person-days." + postID)
        XCTAssertTrue(media.exists)
        let frame = media.frame
        let tapY = min(frame.minY + min(100, frame.height * 0.25), restoredDrawer.frame.minY - 35)
        XCTAssertGreaterThan(tapY, frame.minY + 20)
        let videoPoint = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: tapY))
        videoPoint.tap()
        XCTAssertTrue(wait { restoredDrawer.frame.height < 55 })
        XCTAssertTrue(wait { (restoredStatus.value as? String) == "Playing" },
                      "The first video tap should collapse a raised drawer without pausing.")
        videoPoint.tap()
        XCTAssertTrue(wait { (restoredStatus.value as? String) == "Paused" })
        videoPoint.tap()
        XCTAssertTrue(wait { (restoredStatus.value as? String) == "Playing" })
        XCTAssertTrue(app.buttons["summary.expand." + postID].exists)
    }

    func testGroupOnlyCheckboxKeepsMainOffWhenComposerIsReopened() {
        let app = launch(["--no-demo-events", "--capture-fixture-photo"])
        let groupName = "The reading crew"
        app.buttons["tab.friends"].tap()
        app.buttons["tribe.section.tribes"].tap()
        let tribes = app.scrollViews["friends.circles"]
        let add = app.buttons["friends.circle.add"]
        reveal(add, in: tribes, app: app)
        add.tap()
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText(groupName)
        app.alerts.buttons["Create group"].tap()

        // Use the same profile management action as an ordinary user; give
        // this independent group exactly one person so widening is observable.
        app.buttons["tab.messages"].tap()
        app.buttons["New message"].tap()
        app.buttons["compose.person.tristan"].tap()
        XCTAssertTrue(app.buttons["View profile"].waitForExistence(timeout: 5))
        app.buttons["View profile"].tap()
        app.buttons["profile.tribes"].tap()
        let membership = app.switches.matching(NSPredicate(format: "label == %@", groupName)).firstMatch
        reveal(membership, in: formSurface(app), app: app)
        XCTAssertTrue(membership.identifier.hasPrefix("tribes.membership.group."))
        let groupID = String(membership.identifier.dropFirst("tribes.membership.group.".count))
        toggle(membership, expected: "1")
        app.buttons["Done"].tap()

        openCapturedDraft(app)
        let note = app.buttons["composer.purpose.note"]
        reveal(note, in: composerSurface(app), app: app)
        note.tap()
        let main = app.switches["composer.main.enabled"]
        reveal(main, in: composerSurface(app), app: app)
        XCTAssertEqual(main.value as? String, "1")
        toggle(main, expected: "0")
        let checkbox = app.buttons["composer.group." + groupID]
        reveal(checkbox, in: composerSurface(app), app: app)
        checkbox.tap()
        XCTAssertTrue(wait { checkbox.isSelected })
        let audience = any(app, identifier: "composer.audience.summary")
        reveal(audience, in: composerSurface(app), app: app)
        XCTAssertTrue(onePersonAudience(audience.label))
        reveal(main, in: composerSurface(app), app: app)
        XCTAssertEqual(main.value as? String, "0", "Selecting an independent group must not silently enable Buddies.")

        app.buttons["composer.close"].tap()
        XCTAssertTrue(app.buttons["save-camera-capture"].waitForExistence(timeout: 6))
        app.buttons["save-camera-capture"].tap()
        XCTAssertTrue(app.buttons["composer.publish"].waitForExistence(timeout: 6))
        let restoredMain = app.switches["composer.main.enabled"]
        reveal(restoredMain, in: composerSurface(app), app: app)
        XCTAssertEqual(restoredMain.value as? String, "0")
        let restoredCheckbox = app.buttons["composer.group." + groupID]
        reveal(restoredCheckbox, in: composerSurface(app), app: app)
        XCTAssertTrue(wait { restoredCheckbox.isSelected })
        let restoredAudience = any(app, identifier: "composer.audience.summary")
        reveal(restoredAudience, in: composerSurface(app), app: app)
        XCTAssertTrue(onePersonAudience(restoredAudience.label))
        let publish = app.buttons["composer.publish"]
        XCTAssertEqual(publish.label, "Share post")
        publish.tap()
        XCTAssertTrue(publish.waitForNonExistence(timeout: 8))
    }

    func testOracleVoiceUnavailableStillAcceptsTypedQueryInSameDrawer() throws {
        let app = launch(["--no-demo-events"])
        let monitor = addUIInterruptionMonitor(withDescription: "Oracle voice permission denial") { alert in
            for label in ["Don't Allow", "Don’t Allow"] {
                let deny = alert.buttons[label]
                if deny.exists { deny.tap(); return true }
            }
            return false
        }
        defer { removeUIInterruptionMonitor(monitor) }

        app.buttons["tab.friends"].tap()
        app.buttons["friends.page.1"].tap()
        let overview = app.scrollViews["discovery.home.scroll"]
        XCTAssertTrue(overview.waitForExistence(timeout: 5))
        overview.swipeUp(velocity: .fast)
        let orb = app.buttons["discovery.start"]
        reveal(orb, in: overview, app: app)
        orb.tap()
        let voice = app.buttons["oracle.voice"]
        XCTAssertTrue(voice.waitForExistence(timeout: 5))
        reveal(voice, in: app.scrollViews["oracle.compose"], app: app)
        let close = app.buttons["discovery.drawer.close"]
        XCTAssertTrue(close.exists)
        let originalCloseY = close.frame.midY
        voice.tap()

        // A fresh Simulator can ask for Speech (and, where supported, mic)
        // access. Deny the actual system prompt, without resetting TCC or
        // changing Settings outside this UI scenario.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for application in [app, springboard] {
            let alert = application.alerts.firstMatch
            if alert.waitForExistence(timeout: 1.5) {
                for label in ["Don't Allow", "Don’t Allow"] {
                    let deny = alert.buttons[label]
                    if deny.exists { deny.tap(); break }
                }
            }
        }
        // Trigger the interruption monitor if the OS owns an alert not exposed
        // through either application's ordinary alerts query.
        if app.alerts.firstMatch.exists || springboard.alerts.firstMatch.exists { app.tap() }

        let failure = any(app, identifier: "oracle.voice.error")
        guard failure.waitForExistence(timeout: 8) else {
            let cancel = app.buttons["oracle.voice.cancel"]
            if cancel.exists, voice.label == "Finish Oracle recording" {
                cancel.tap()
                throw XCTSkip("This Simulator has working authorized voice input; run denial coverage on an explicitly denied test device.")
            }
            let diagnostic = XCTAttachment(string: app.debugDescription)
            diagnostic.name = "Oracle-Voice-Missing-Result"; diagnostic.lifetime = .keepAlways; add(diagnostic)
            XCTFail("Voice must start recording or explain why it is unavailable.")
            return
        }
        XCTAssertFalse(failure.label.isEmpty)
        let prompt = any(app, identifier: "discovery.prompt")
        reveal(prompt, in: app.scrollViews["oracle.compose"], app: app)
        prompt.tap()
        prompt.typeText("People who enjoy books and quiet walks")
        let review = app.buttons["oracle.review"]
        reveal(review, in: app.scrollViews["oracle.compose"], app: app)
        XCTAssertTrue(review.isEnabled, "Voice failure must not block the typed query.")
        review.tap()
        let submit = app.buttons["oracle.submit"]
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        reveal(submit, in: app.scrollViews["oracle.compose"], app: app)
        submit.tap()
        XCTAssertTrue(app.scrollViews["oracle.results"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.candidate.candidate-")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.navigationBars.matching(identifier: "Oracle").count, 1)
        XCTAssertEqual(close.frame.midY, originalCloseY, accuracy: 3,
                       "Typed review and results should remain in the same Oracle drawer.")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["discovery.start"].exists)
    }

    private func toggle(_ element: XCUIElement, expected: String) {
        // Native Toggle AX frames include the whole label row. Its midpoint
        // can be empty padding; tap the observed trailing switch region.
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertTrue(wait { (element.value as? String) == expected })
    }

    private func onePersonAudience(_ text: String) -> Bool {
        text.contains("1 people, plus you") || text.contains("1 person, plus you")
    }

    private func openCapturedDraft(_ app: XCUIApplication) {
        app.buttons["tab.capture"].tap()
        let ready = app.buttons["save-camera-capture"]
        XCTAssertTrue(ready.waitForExistence(timeout: 15))
        ready.tap()
        XCTAssertTrue(app.buttons["composer.publish"].waitForExistence(timeout: 6))
    }

    private func showEvents(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["tab.friends"].waitForExistence(timeout: 6))
        app.buttons["tab.friends"].tap()
        XCTAssertTrue(app.buttons["tribe.section.events"].waitForExistence(timeout: 6))
        app.buttons["tribe.section.events"].tap()
        XCTAssertTrue(app.buttons["events.new"].waitForExistence(timeout: 6))
    }

    private func eventCard(_ app: XCUIApplication, title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "events.open.", title)).firstMatch
    }

    private func publicationMemory(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "event.post.publication-")).firstMatch
    }

    private func any(_ app: XCUIApplication, identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func eventList(_ app: XCUIApplication) -> XCUIElement {
        app.scrollViews.matching(NSPredicate(format: "identifier != %@ AND identifier != %@", "home-feed", "friends.circles")).firstMatch
    }

    private func composerSurface(_ app: XCUIApplication) -> XCUIElement {
        app.scrollViews.matching(NSPredicate(format: "identifier != %@ AND identifier != %@", "home-feed", "friends.circles")).firstMatch
    }

    private func formSurface(_ app: XCUIApplication) -> XCUIElement {
        if app.collectionViews.firstMatch.exists { return app.collectionViews.firstMatch }
        if app.tables.firstMatch.exists { return app.tables.firstMatch }
        return composerSurface(app)
    }

    private func wait(timeout: TimeInterval = 6, _ condition: @escaping () -> Bool) -> Bool {
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)], timeout: timeout) == .completed
    }

    private func dragSummaryHandle(_ app: XCUIApplication, drawer: XCUIElement, distance: CGFloat) {
        let handles = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Highlights height")).allElementsBoundByIndex
        let headerBand = CGRect(x: drawer.frame.minX, y: drawer.frame.minY, width: drawer.frame.width, height: 26)
        guard let handle = handles.first(where: { element in
            let frame = element.frame
            return frame.width > 0 && frame.height > 0 && frame.intersects(headerBand)
        }) else {
            XCTFail("The visible highlights height handle must be accessible.")
            return
        }
        let frame = handle.frame
        XCTAssertTrue(app.frame.contains(frame))
        let point = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: frame.midY))
        point.press(forDuration: 0.05, thenDragTo: point.withOffset(CGVector(dx: 0, dy: distance)),
                    withVelocity: .slow, thenHoldForDuration: 0.15)
        XCTAssertTrue(wait(timeout: 3) { drawer.exists })
    }

    private func viewport(_ scroll: XCUIElement, app: XCUIApplication) -> CGRect {
        var result = scroll.frame.intersection(app.frame)
        for bar in app.navigationBars.allElementsBoundByIndex where bar.exists {
            let frame = bar.frame
            // The iOS 26 glass bar can report an AX frame extending far into
            // content. Keyboard accessory bars are not the top navigation bar.
            if frame.intersects(result), frame.minY <= result.minY + 90 {
                let lower = max(result.minY, min(frame.maxY, frame.minY + 88))
                result = CGRect(x: result.minX, y: lower, width: result.width, height: result.maxY - lower)
            }
        }
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists, keyboard.frame.intersects(result) {
            result.size.height = max(0, keyboard.frame.minY - result.minY)
        }
        return result.insetBy(dx: 3, dy: 8)
    }

    /// Scroll from the empty right padding so setup cannot acquire a portrait
    /// drag, a video hold, a date swipe, or a text-field editing gesture.
    private func reveal(_ target: XCUIElement, in scroll: XCUIElement, app: XCUIApplication) {
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        for attempt in 0..<20 {
            let usable = viewport(scroll, app: app)
            guard usable.width > 30, usable.height > 44 else { break }
            if target.exists {
                let frame = target.frame
                if frame.width > 0, frame.height > 0, frame.minX.isFinite, frame.minY.isFinite {
                    let visible = frame.intersection(usable)
                    let required = min(max(1, frame.height * 0.55), 44)
                    // A first card may align with the scroll viewport's edge;
                    // its central activation point remains fully usable.
                    if !visible.isNull, visible.height >= required,
                       usable.contains(CGPoint(x: frame.midX, y: frame.midY)),
                       visible.width >= min(44, frame.width - 2), target.isHittable { return }
                    let distance = max(-usable.height * 0.44, min(usable.height * 0.44, usable.midY - frame.midY))
                    let movement = abs(distance) < 12 ? -24 : distance
                    let startY = movement < 0 ? usable.maxY - usable.height * 0.2 : usable.minY + usable.height * 0.2
                    let start = app.coordinate(withNormalizedOffset: .zero)
                        .withOffset(CGVector(dx: usable.maxX - 8, dy: startY))
                    start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: movement)),
                                withVelocity: .fast, thenHoldForDuration: 0.1)
                    continue
                }
            }
            let start = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: usable.maxX - 8, dy: attempt < 12 ? usable.maxY - 35 : usable.minY + 35))
            let distance = usable.height * (attempt < 12 ? -0.45 : 0.45)
            start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)),
                        withVelocity: .fast, thenHoldForDuration: 0.1)
        }
        XCTFail("Control \(target.identifier) was not reachable. Target: \(target.exists ? target.frame : .zero); viewport: \(viewport(scroll, app: app))")
    }
}
