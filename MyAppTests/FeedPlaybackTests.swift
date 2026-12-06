import AVFoundation
import XCTest
@testable import MyApp

@MainActor
final class FeedPlaybackTests: XCTestCase {
    func testDailyGateRequiresAReflectionOnTheOwnersLocalDay() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let me = Person(id: "me", name: "Me", username: "me", avatar: "", homebase: "")
        let seed = SeedData(currentUserID: me.id, people: [me], photos: [], messages: [], friendIDs: [])
        let store = AppStore(persistenceURL: folder.appending(path: "journal.json"), seed: seed)
        let today = JournalCalendar.calendar.startOfDay(for: Date()).addingTimeInterval(120)
        let yesterday = try XCTUnwrap(JournalCalendar.calendar.date(byAdding: .day, value: -1, to: today))
        store.state.seed.photos.append(JournalPhoto(id: "yesterday", ownerID: me.id, filename: "old.mp4",
            date: yesterday, location: "", kind: .video, isReflection: true))
        XCTAssertFalse(store.hasDailyReflection(on: today))
        for purpose in [PostPurpose.note, .eventProposal] {
            let id = purpose.rawValue
            store.state.seed.photos.append(JournalPhoto(id: id, ownerID: me.id, filename: "\(id).mp4",
                date: today, location: "", kind: .video, isReflection: true))
            store.state.tribe.posts[id] = PostContext(purpose: purpose, audience: .privateOnly, eventID: nil,
                questionID: "question", questionText: "A question", includeInBook: true,
                bookRecipientIDs: [], discoveryEligible: false)
        }
        XCTAssertFalse(store.hasDailyReflection(on: today), "Explicit note/event purpose overrides a legacy reflection flag.")
        store.state.seed.photos.append(JournalPhoto(id: "private-today", ownerID: me.id, filename: "private.mp4",
            date: today, location: "", kind: .video, isReflection: false))
        store.state.tribe.posts["private-today"] = PostContext(purpose: .dailyReflection, audience: .privateOnly,
            eventID: nil, questionID: nil, questionText: nil, includeInBook: false, bookRecipientIDs: [], discoveryEligible: false)
        XCTAssertTrue(store.hasDailyReflection(on: today), "A committed private daily reflection counts.")
    }

    func testDrawerHeightIsBoundedOnCompactAndLargeVideoAreas() {
        for available: CGFloat in [84, 200, 480, 800] {
            for requested in [-200.0, 110, 150, 10_000, Double.nan] {
                let height = FeedSummaryLayout.height(mode: .preview, preview: requested, available: available)
                XCTAssertTrue(height.isFinite)
                XCTAssertLessThanOrEqual(height, available)
                XCTAssertGreaterThanOrEqual(height, FeedSummaryLayout.collapsedHeight)
            }
            XCTAssertLessThanOrEqual(FeedSummaryLayout.height(mode: .expanded, preview: 150, available: available), available)
        }
    }

    func testCitationSupersedesAnOlderScrubSeekOnTheSamePlayer() async throws {
        let reel = ReelPlayback(), url = try recordingURL()
        defer { reel.dispose() }
        await reel.activate(url: url, active: true, autoplay: true, haptics: false)
        let player = try XCTUnwrap(reel.player)
        reel.beginScrub(fraction: 0.75)
        reel.endScrub(cancelled: false)
        reel.seekToCitation(seconds: 2)
        try await waitFor(player, at: 2, rate: 1)
        XCTAssertTrue(reel.player === player)
        XCTAssertTrue(reel.isPlaying)
        XCTAssertFalse(reel.scrubbing)
    }

    func testPausedCitationAndTemporaryHoldsKeepExplicitPause() async throws {
        let reel = ReelPlayback(), url = try recordingURL()
        defer { reel.dispose() }
        await reel.activate(url: url, active: true, autoplay: true, haptics: false)
        let player = try XCTUnwrap(reel.player)
        reel.toggle()
        XCTAssertFalse(reel.intendsToPlay)
        reel.holdCenter(true); reel.holdCenter(false)
        reel.boost(true); reel.boost(false)
        XCTAssertEqual(player.rate, 0)
        reel.seekToCitation(seconds: 3)
        try await waitFor(player, at: 3, rate: 0)
        XCTAssertFalse(reel.isPlaying)
        XCTAssertFalse(reel.intendsToPlay)
    }

    func testTapDuringPendingCitationChangesTheLatestResumeIntent() async throws {
        let reel = ReelPlayback(), url = try recordingURL()
        defer { reel.dispose() }
        await reel.activate(url: url, active: true, autoplay: true, haptics: false)
        let player = try XCTUnwrap(reel.player)
        reel.seekToCitation(seconds: 4)
        reel.toggle() // The seek is paused physically, but the logical intent was playing.
        try await waitFor(player, at: 4, rate: 0)
        XCTAssertFalse(reel.intendsToPlay)
        reel.seekToCitation(seconds: 2)
        reel.toggle()
        try await waitFor(player, at: 2, rate: 1)
        XCTAssertTrue(reel.intendsToPlay)
    }

    func testNavigationInvalidatesPendingCitationResume() async throws {
        let reel = ReelPlayback(), url = try recordingURL()
        defer { reel.dispose() }
        await reel.activate(url: url, active: true, autoplay: true, haptics: false)
        let player = try XCTUnwrap(reel.player)
        reel.seekToCitation(seconds: 3)
        reel.suspend()
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(player.rate, 0)
        XCTAssertFalse(reel.isPlaying)
        XCTAssertFalse(reel.intendsToPlay)
    }

    private func recordingURL() throws -> URL {
        try XCTUnwrap(MediaLibrary.shared.url(for: "Accounts/tristan/reflection-2026-12-03.mp4"))
    }

    private func waitFor(_ player: AVPlayer, at target: Double, rate: Float,
                         file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline && (abs(player.currentTime().seconds - target) > 0.3 || player.rate != rate) {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(player.currentTime().seconds, target, accuracy: 0.4, file: file, line: line)
        XCTAssertEqual(player.rate, rate, file: file, line: line)
    }
}
