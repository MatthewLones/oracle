import XCTest

final class ProfileAvatarUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch(reset: Bool = true) throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Avatar UI editing/reset coverage runs only on Simulator.")
        #else
        let app = XCUIApplication(); app.launchArguments = ["--light", "--snapshot", "--no-demo-events"] + (reset ? ["--reset-demo"] : [])
        app.launch(); XCTAssertTrue(app.buttons["tab.profile"].waitForExistence(timeout: 10)); return app
        #endif
    }
    func testOwnPhotoViewerSupportsTapAndDragDismissal() throws {
        let app = try launch(); app.buttons["tab.profile"].tap()
        let avatar = app.buttons["profile.avatar.evan"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 5)); avatar.tap()
        XCTAssertTrue(app.buttons["profile.photo.close"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["profile.photo.viewer.edit"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(avatar.waitForExistence(timeout: 5)); avatar.tap()
        XCTAssertTrue(app.buttons["profile.photo.close"].waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)))
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
    }
    func testJournalPhotoUsesCommonZoomCropAndPersistsAsAvatar() throws {
        let app = try launch(); app.buttons["tab.profile"].tap()
        app.buttons["profile.photo.edit"].tap()
        for title in ["Photo Library", "From journal", "Camera"] { XCTAssertTrue(app.buttons[title].exists) }
        app.buttons["From journal"].tap()
        let photo = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.photo.journal.")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5)); photo.tap()
        let crop = app.scrollViews["profile.photo.crop.scroll"]
        XCTAssertTrue(crop.waitForExistence(timeout: 5))
        crop.pinch(withScale: 1.5, velocity: 1)
        let point = crop.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        point.press(forDuration: 0.05, thenDragTo: point.withOffset(CGVector(dx: -35, dy: 20)))
        app.buttons["profile.photo.crop.rotate"].tap()
        app.buttons["profile.photo.crop.save"].tap()
        let avatar = app.buttons["profile.avatar.evan"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        XCTAssertEqual(avatar.value as? String, "Custom photo")
        avatar.tap(); XCTAssertTrue(app.buttons["profile.photo.close"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Profile-Cropped-Photo-Fullscreen"; screenshot.lifetime = .keepAlways; add(screenshot)
        app.buttons["profile.photo.close"].tap(); app.terminate()
        let restored = try launch(reset: false); restored.buttons["tab.profile"].tap()
        XCTAssertEqual(restored.buttons["profile.avatar.evan"].value as? String, "Custom photo")
    }
    func testOtherPersonsPhotoHasNoEditAndNativeProfileBackStillWorks() throws {
        let app = try launch()
        let author = app.buttons["feed-author.tristan"]
        XCTAssertTrue(author.waitForExistence(timeout: 5)); author.tap()
        let avatar = app.buttons["profile.avatar.tristan"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 5)); avatar.tap()
        XCTAssertTrue(app.buttons["profile.photo.close"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["profile.photo.viewer.edit"].exists)
        app.buttons["profile.photo.close"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(author.waitForExistence(timeout: 5))
    }

    func testSettingsPhotoEditUsesCropperAndSaveChangesKeepsNewAvatar() throws {
        let app = try launch(); app.buttons["tab.profile"].tap()
        app.buttons["settings"].tap()
        app.buttons["Edit profile"].tap()
        app.buttons["settings.profile.avatar.edit"].tap()
        app.buttons["From journal"].tap()
        let photo = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.photo.journal.")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5)); photo.tap()
        XCTAssertTrue(app.buttons["profile.photo.crop.save"].waitForExistence(timeout: 5))
        app.buttons["profile.photo.crop.save"].tap()
        let avatar = app.buttons["settings.profile.avatar"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        XCTAssertEqual(avatar.value as? String, "Custom photo")
        app.buttons["Save Changes"].tap()
        app.buttons["Close"].tap()
        XCTAssertEqual(app.buttons["profile.avatar.evan"].value as? String, "Custom photo", "Saving text fields must not restore the old avatar.")
        app.terminate()
        let restored = try launch(reset: false); restored.buttons["tab.profile"].tap()
        XCTAssertEqual(restored.buttons["profile.avatar.evan"].value as? String, "Custom photo")
    }

    func testNativePhotoLibraryCanCancelWithoutChangingAvatar() throws {
        let app = try launch(); app.buttons["tab.profile"].tap()
        let avatar = app.buttons["profile.avatar.evan"]
        let previous = avatar.value as? String
        app.buttons["profile.photo.edit"].tap()
        app.buttons["Photo Library"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        XCTAssertEqual(avatar.value as? String, previous)
        XCTAssertFalse(app.buttons["profile.photo.crop.save"].exists)
    }

    func testNativePhotoLibrarySelectionOpensCropAndSaves() throws {
        let app = try launch(); app.buttons["tab.profile"].tap()
        let edit = app.descendants(matching: .any).matching(identifier: "profile.photo.edit").firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.press(forDuration: 0.1)
        let source = app.buttons["Photo Library"]
        if !source.waitForExistence(timeout: 3) { edit.press(forDuration: 0.1) }
        XCTAssertTrue(source.waitForExistence(timeout: 3))
        source.tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
        // The lead seeds one actual photo into the test Simulator's library.
        // Match a native asset label rather than a toolbar image.
        let photo = app.images.matching(NSPredicate(format: "label BEGINSWITH %@", "Photo,")).firstMatch
        let found = photo.waitForExistence(timeout: 5)
        if !found {
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = "Native-Avatar-Photo-Library-Hierarchy"; hierarchy.lifetime = .keepAlways; add(hierarchy)
        }
        XCTAssertTrue(found, "The seeded native photo must be selectable.")
        let frame = photo.frame
        XCTAssertGreaterThan(frame.width, 0)
        XCTAssertTrue(app.frame.contains(frame), "Select a complete, visible native photo tile.")
        // Photos exposes virtual image nodes without an activation point.
        // Use the observed tile center for the actual native touch.
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
        XCTAssertTrue(app.buttons["profile.photo.crop.save"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.images.matching(identifier: "PXGGridLayout-Info").firstMatch.exists)
        app.buttons["profile.photo.crop.save"].tap()
        let avatar = app.buttons["profile.avatar.evan"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        XCTAssertEqual(avatar.value as? String, "Custom photo")
    }
}
