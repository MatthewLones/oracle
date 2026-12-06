import XCTest

final class DiscoveryUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Reset-enabled fixtures are confined to Simulator; preserve the physical journal.")
        #endif
    }

    private func launch(_ appearance: String = "--light", reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--snapshot", appearance, "--no-demo-events"] + (reset ? ["--reset-demo"] : [])
        app.launch()
        XCTAssertTrue(app.buttons["tab.friends"].waitForExistence(timeout: 10))
        app.buttons["tab.friends"].tap()
        app.buttons["friends.page.1"].tap()
        XCTAssertTrue(app.scrollViews["discovery.home.scroll"].waitForExistence(timeout: 5))
        return app
    }

    func testReadyPopupIsRemoved() {
        let app = launch()
        XCTAssertFalse(app.alerts["Your discovery is ready"].exists)
        XCTAssertTrue(app.buttons["discovery.pile.ready"].exists)
        XCTAssertFalse(app.buttons["discovery.pile.incoming"].exists)
        XCTAssertFalse(app.buttons["discovery.pile.outgoing"].exists)
        XCTAssertFalse(app.staticTexts["It's a match!"].exists)
    }

    func testHomeTakeoverAndOracleRefinement() {
        let app = launch()
        let ready = app.buttons["discovery.pile.ready"]
        XCTAssertTrue(ready.waitForExistence(timeout: 5))
        XCTAssertEqual(ready.frame.midX, app.frame.midX, accuracy: 3)
        XCTAssertFalse(app.buttons["discovery.start"].isHittable)
        openOracle(app)
        XCTAssertTrue(app.buttons["oracle.voice"].exists)
        let filters = app.buttons["oracle.filters"]
        reveal(filters, in: app.scrollViews["oracle.compose"])
        filters.tap()
        select(app, picker: "discovery.filter.degree", value: "Anyone")
        select(app, picker: "discovery.filter.age", value: "25–34")
        select(app, picker: "discovery.filter.gender", value: "Men")
        select(app, picker: "discovery.filter.scope", value: "My Province")
        XCTAssertTrue(selected(control(app, "discovery.filter.degree"), contains: "Anyone"))
        XCTAssertTrue(selected(control(app, "discovery.filter.age"), contains: "25–34"))
        attach(app, "Oracle-Voice-First-Refinement")
        closeDrawer(app)
        XCTAssertTrue(app.buttons["discovery.start"].isHittable)
    }

    func testSearchPassAndRequestPersistAcrossRelaunch() {
        var app = launch()
        openOracle(app)
        submitQuery("Someone to golf with", in: app)
        let first = candidateButtons(app).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        let firstID = first.identifier
        first.tap()
        app.buttons["discovery.candidate.pass." + candidateID(firstID)].tap()
        XCTAssertTrue(app.buttons[firstID].waitForNonExistence(timeout: 5))
        let next = candidateButtons(app).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        let nextID = next.identifier
        reveal(next, in: app.scrollViews["oracle.results"])
        next.tap()
        app.buttons["discovery.candidate.request." + candidateID(nextID)].tap()
        XCTAssertTrue(app.buttons[nextID].waitForNonExistence(timeout: 5))
        closeDrawer(app)
        app.terminate()
        app = launch(reset: false)
        openOracle(app)
        XCTAssertTrue(app.scrollViews["oracle.results"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons[firstID].exists)
        XCTAssertFalse(app.buttons[nextID].exists)
        attach(app, "Oracle-Decisions-Preserved-After-Relaunch")
    }

    func testIncomingApprovalAndOnlyLeftOutgoingRevoke() {
        let app = launch()
        consumeReadyTakeover(app)
        app.buttons["discovery.pile.outgoing"].tap()
        let outgoing = app.buttons["discovery.entry.demo-2"]
        reveal(outgoing, in: app.scrollViews["discovery.browser"])
        outgoing.swipeRight()
        XCTAssertTrue(outgoing.exists)
        XCTAssertFalse(app.buttons["Approve"].exists)
        outgoing.swipeLeft()
        let revoke = app.buttons["discovery.revoke.demo-2"]
        reveal(revoke, in: app.scrollViews["discovery.browser"])
        revoke.tap()
        XCTAssertTrue(outgoing.waitForNonExistence(timeout: 5))
        closeDrawer(app)
        app.buttons["discovery.pile.incoming"].tap()
        let incoming = app.buttons["discovery.entry.demo-5"]
        reveal(incoming, in: app.scrollViews["discovery.browser"])
        incoming.swipeRight()
        // A committed right swipe approves directly; the transient feedback
        // label is not a second confirmation button.
        XCTAssertTrue(incoming.waitForNonExistence(timeout: 5))
        closeDrawer(app)
        XCTAssertTrue(app.buttons["discovery.pile.ready"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["discovery.pile.incoming"].exists)
        app.buttons["discovery.pile.ready"].tap()
        XCTAssertTrue(app.buttons["discovery.unwrap"].waitForExistence(timeout: 5))
    }

    func testRevealVerticalCardsActivityAndMessageRouting() {
        let app = launch()
        openReady(app)
        app.buttons["discovery.unwrap"].tap()
        let message = app.buttons["discovery.profile.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 7))
        let scroll = app.scrollViews["discovery.card.scroll"]
        XCTAssertFalse(app.buttons["discovery.profile.call"].exists)
        let avatar = app.buttons["profile.avatar.tristan"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        avatar.tap()
        let closePhoto = app.buttons["profile.photo.close"]
        XCTAssertTrue(closePhoto.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["profile.photo.edit"].exists)
        closePhoto.tap()
        let chat = app.buttons["discovery.activity.chat"]
        reveal(chat, in: scroll)
        XCTAssertTrue(chat.isHittable)
        attach(app, "Discovery-Natural-Profile-To-Activity")
        chat.tap()
        XCTAssertTrue(app.descendants(matching: .any)["message-input"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tab.messages"].isSelected)
        XCTAssertFalse(app.buttons["discovery.drawer.close"].exists)
    }

    func testUnwrappedDiscoveryLeavesTakeoverAfterSecondViewing() {
        let app = launch()
        openReady(app)
        app.buttons["discovery.unwrap"].tap()
        XCTAssertTrue(app.buttons["discovery.profile.message"].waitForExistence(timeout: 7))
        closeDrawer(app)
        XCTAssertEqual(app.buttons["discovery.pile.ready"].value as? String, "3 people waiting to be opened")
        app.buttons["discovery.pile.ready"].tap()
        XCTAssertTrue(app.buttons["discovery.profile.message"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["discovery.unwrap"].exists)
        closeDrawer(app)
        XCTAssertEqual(app.buttons["discovery.pile.ready"].value as? String, "2 people waiting to be opened")
        app.buttons["discovery.pile.ready"].tap()
        XCTAssertTrue(app.buttons["discovery.unwrap"].waitForExistence(timeout: 5))
        app.buttons["discovery.unwrap"].tap()
        XCTAssertTrue(app.buttons["profile.avatar.jiv"].waitForExistence(timeout: 5))
    }

    func testDarkDrawersRemainDismissible() {
        let app = launch("--dark")
        openReady(app)
        closeDrawer(app)
        openOracle(app)
        submitQuery("People who enjoy a quiet walk", in: app)
        XCTAssertTrue(candidateButtons(app).firstMatch.waitForExistence(timeout: 8))
        attach(app, "Oracle-Results-Dark")
        closeDrawer(app)
        XCTAssertTrue(app.buttons["tab.home"].isHittable)
    }

    func testOnlyOuterOracleSectionSnapsWhileResultsScrollNaturally() {
        let app = launch()
        let home = app.scrollViews["discovery.home.scroll"]
        home.swipeUp(velocity: .fast)
        XCTAssertTrue(app.buttons["discovery.start"].isHittable)
        XCTAssertFalse(app.buttons["discovery.pile.ready"].isHittable)
        home.swipeDown(velocity: .fast)
        XCTAssertTrue(app.buttons["discovery.pile.ready"].isHittable)
        openOracle(app)
        submitQuery("Someone to share an adventure", in: app)
        let results = app.scrollViews["oracle.results"]
        let first = candidateButtons(app).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        let before = first.frame.minY
        let start = results.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -120)),
                    withVelocity: .slow, thenHoldForDuration: 0.3)
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _,_ in first.exists && first.frame.minY < before - 35 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 5), .completed,
                       "A short result scroll should retain a continuous offset rather than reel-page snapping.")
        attach(app, "Oracle-Natural-Result-Scroll")
    }

    private func openReady(_ app: XCUIApplication) {
        let ready = app.buttons["discovery.pile.ready"]
        reveal(ready, in: app.scrollViews["discovery.home.scroll"], direction: .down)
        ready.tap()
        XCTAssertTrue(app.buttons["discovery.unwrap"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["discovery.entry.demo-0"].exists, "The takeover opens the gift directly.")
    }

    private func consumeReadyTakeover(_ app: XCUIApplication) {
        for _ in 0..<8 {
            let ready = app.buttons["discovery.pile.ready"]
            if !ready.exists { break }
            ready.tap()
            let unwrap = app.buttons["discovery.unwrap"]
            if unwrap.waitForExistence(timeout: 1.5) { unwrap.tap() }
            XCTAssertTrue(app.buttons["discovery.profile.message"].waitForExistence(timeout: 7))
            closeDrawer(app)
        }
        XCTAssertFalse(app.buttons["discovery.pile.ready"].exists)
        XCTAssertTrue(app.buttons["discovery.pile.incoming"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["discovery.pile.outgoing"].exists)
    }

    private func openOracle(_ app: XCUIApplication) {
        let start = app.buttons["discovery.start"], home = app.scrollViews["discovery.home.scroll"]
        for _ in 0..<3 where !start.isHittable { home.swipeUp() }
        XCTAssertTrue(start.isHittable)
        start.tap()
        XCTAssertTrue(app.buttons["discovery.drawer.close"].waitForExistence(timeout: 5))
    }

    private func submitQuery(_ text: String, in app: XCUIApplication) {
        let prompt = app.textFields["discovery.prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        reveal(prompt, in: app.scrollViews["oracle.compose"])
        prompt.tap(); prompt.typeText(text)
        reveal(app.buttons["oracle.review"], in: app.scrollViews["oracle.compose"])
        app.buttons["oracle.review"].tap()
        XCTAssertTrue(app.buttons["oracle.submit"].waitForExistence(timeout: 5))
        app.buttons["oracle.submit"].tap()
        XCTAssertTrue(app.scrollViews["oracle.results"].waitForExistence(timeout: 8))
    }

    private func candidateButtons(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.candidate.candidate-"))
    }
    private func candidateID(_ identifier: String) -> String { String(identifier.dropFirst("discovery.candidate.".count)) }
    private enum Direction { case up, down }

    private func usableViewport(of scroll: XCUIElement) -> CGRect {
        let app = XCUIApplication()
        var viewport = scroll.frame.intersection(app.frame)
        // Native ScrollView AX bounds can include the navigation/safe-area
        // region. Only visible content below the active bar is a tap target.
        for bar in app.navigationBars.allElementsBoundByIndex where bar.exists {
            let frame = bar.frame
            if frame.intersects(viewport), frame.maxY < viewport.maxY {
                viewport = CGRect(x: viewport.minX, y: max(viewport.minY, frame.maxY),
                                  width: viewport.width, height: viewport.maxY - max(viewport.minY, frame.maxY))
            }
        }
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists, keyboard.frame.intersects(viewport) {
            viewport.size.height = max(0, keyboard.frame.minY - viewport.minY)
        }
        return viewport.insetBy(dx: 3, dy: 8)
    }

    private func reveal(_ element: XCUIElement, in scroll: XCUIElement, direction: Direction = .up) {
        for attempt in 0..<18 {
            let viewport = usableViewport(of: scroll)
            guard viewport.width > 0, viewport.height > 44 else { break }
            if element.exists {
                let frame = element.frame
                if frame.width > 0, frame.height > 0, frame.minY.isFinite, frame.maxY.isFinite {
                    let visible = frame.intersection(viewport)
                    let requiredHeight = min(max(1, frame.height - 2), viewport.height * 0.92)
                    // Check real geometry before isHittable: offscreen native
                    // controls can otherwise raise "Activation point invalid".
                    if !visible.isNull, visible.height >= requiredHeight,
                       visible.width >= min(frame.width - 2, 44), element.isHittable { return }
                    let distance = max(-viewport.height * 0.42,
                                       min(viewport.height * 0.42, viewport.midY - frame.midY))
                    let movement = abs(distance) < 10 ? (direction == .up ? -24.0 : 24.0) : distance
                    let y = movement < 0 ? viewport.maxY - viewport.height * 0.22 : viewport.minY + viewport.height * 0.22
                    let start = scroll.coordinate(withNormalizedOffset: .zero)
                        .withOffset(CGVector(dx: viewport.maxX - 10 - scroll.frame.minX, dy: y - scroll.frame.minY))
                    start.press(forDuration: 0.01,
                                thenDragTo: start.withOffset(CGVector(dx: 0, dy: movement)),
                                withVelocity: .fast, thenHoldForDuration: 0.1)
                    continue
                }
            }
            // A lazy element not yet mounted needs a native pan. Search the
            // initial direction, then reverse instead of repeatedly overshooting.
            let searchUp = attempt < 9 ? direction == .up : direction != .up
            if searchUp { scroll.swipeUp(velocity: .fast) }
            else { scroll.swipeDown(velocity: .fast) }
        }
        let frame = element.exists ? element.frame : .zero
        XCTFail("Could not reveal \(element.identifier). Target: \(frame); usable viewport: \(usableViewport(of: scroll)); scroll: \(scroll.frame)")
    }
    private func closeDrawer(_ app: XCUIApplication) {
        app.buttons["discovery.drawer.close"].tap()
        XCTAssertTrue(app.buttons["discovery.drawer.close"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.scrollViews["discovery.home.scroll"].exists)
    }
    private func selected(_ element: XCUIElement, contains value: String) -> Bool {
        element.label.contains(value) || (element.value as? String)?.contains(value) == true
    }
    private func control(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        // SwiftUI menu pickers may be exposed as PopUpButton rather than Button.
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
    private func select(_ app: XCUIApplication, picker: String, value: String) {
        let pickerControl = control(app, picker)
        reveal(pickerControl, in: app.scrollViews["oracle.compose"])
        pickerControl.tap()
        app.buttons[value].tap()
    }
    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
