import AVFoundation
import XCTest
@testable import MyApp

@MainActor final class ReelResponsivenessTests: XCTestCase {
    private func videos() throws -> [URL] {
        try ["Accounts/tristan/reflection-2026-12-03.mp4", "Accounts/jiv/reflection-2026-12-03.mp4",
             "Accounts/jiv/reflection-2-2026-12-03.mp4", "Accounts/juan/reflection-2026-12-03.mp4",
             "Accounts/evan/matt-reflection-2026-12-03.mp4"].map { try XCTUnwrap(MediaLibrary.shared.url(for: $0)) }
    }

    func testNextReelRetainsActualPrerollAndDecodedFramesBeforeAndAfterFirstFocus() async throws {
        let urls = try videos(), pool = ReelPlaybackPool()
        defer { pool.suspendAll(); pool.clear() }
        await pool.updateWindow(orderedURLs: urls, focused: urls[0])
        let next = pool.playback(for: urls[1])
        let player = try XCTUnwrap(next.player), firstFrame = try XCTUnwrap(next.firstFrame)
        XCTAssertEqual(player.currentItem?.status, .readyToPlay)
        XCTAssertTrue(next.ready); XCTAssertTrue(next.prerolled); XCTAssertTrue(next.prepared)
        XCTAssertEqual(player.rate, 0)
        XCTAssertGreaterThan(next.cachedPreviewCount, 0)
        await next.activate(url: urls[1], active: true, autoplay: true, haptics: false)
        XCTAssertTrue(next.player === player)
        XCTAssertTrue(next.firstFrame === firstFrame)
        XCTAssertEqual(player.rate, 1)
        next.suspend()
        await pool.updateWindow(orderedURLs: urls, focused: urls[1])
        XCTAssertTrue(pool.playback(for: urls[1]) === next)
        XCTAssertTrue(next.player === player)
        XCTAssertTrue(next.firstFrame === firstFrame)
        XCTAssertLessThanOrEqual(pool.preparedPlayerCount, ReelPlaybackPool.capacity)
    }

    func testMovingWarmWindowEvictsDistantPlayersAndKeepsTheNeighborDecoded() async throws {
        let urls = try videos(), pool = ReelPlaybackPool()
        defer { pool.suspendAll(); pool.clear() }
        await pool.updateWindow(orderedURLs: urls, focused: urls[1])
        let distant = pool.playback(for: urls[0]), neighbor = pool.playback(for: urls[3])
        let retainedPlayer = try XCTUnwrap(neighbor.player)
        XCTAssertNotNil(distant.player); XCTAssertTrue(neighbor.prepared)
        await pool.updateWindow(orderedURLs: urls, focused: urls[4])
        XCTAssertNil(distant.player, "Eviction must release the item/decoder, not merely remove metadata.")
        XCTAssertTrue(pool.playback(for: urls[3]) === neighbor)
        XCTAssertTrue(neighbor.player === retainedPlayer)
        XCTAssertNotNil(neighbor.firstFrame)
        XCTAssertLessThanOrEqual(pool.preparedPlayerCount, ReelPlaybackPool.capacity)
    }

    func testRapidScrubRequestsDeliverLatestDecodedPreviewWithoutRestartStarvation() async throws {
        let url = try videos()[0], reel = ReelPlayback()
        defer { reel.dispose() }
        await reel.prepare(url: url)
        let player = try XCTUnwrap(reel.player)
        await player.seek(to: CMTime(seconds: 3, preferredTimescale: 600))
        await reel.activate(url: url, active: true, autoplay: true, haptics: false)
        XCTAssertGreaterThan(reel.duration, 0)
        let initialDecodes = reel.completedPreviewDecodes
        reel.beginScrub(fraction: 0.1)
        let frozenTime = player.currentTime().seconds
        for index in 1...24 {
            reel.updateScrub(fraction: Double(index) / 30)
            XCTAssertNotNil(reel.preview, "A completed warm frame should be available immediately.")
            try await Task.sleep(for: .milliseconds(8))
            XCTAssertEqual(player.currentTime().seconds, frozenTime, accuracy: 0.06,
                           "Preview/thumb movement must not seek the paused main video.")
        }
        let requested = reel.duration * 0.8
        XCTAssertEqual(reel.previewTime, requested, accuracy: 0.001)
        XCTAssertEqual(reel.elapsed, requested, accuracy: 0.001)
        let deadline = Date().addingTimeInterval(4)
        while abs((reel.decodedPreviewTime ?? -10) - requested) > 0.11, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(try XCTUnwrap(reel.decodedPreviewTime), requested, accuracy: 0.11)
        XCTAssertGreaterThan(reel.completedPreviewDecodes, initialDecodes)
        XCTAssertEqual(player.currentTime().seconds, frozenTime, accuracy: 0.06)
        XCTAssertEqual(player.rate, 0)
        reel.endScrub(cancelled: false)
        try await assertSeekCompleted(player, near: requested, rate: 1)
        XCTAssertTrue(reel.isPlaying)
    }

    func testPausedScrubCommitsOnlyOnReleaseAndCancellationDoesNotSeekOrResume() async throws {
        let url = try videos()[0], reel = ReelPlayback()
        defer { reel.dispose() }
        await reel.prepare(url: url)
        let player = try XCTUnwrap(reel.player)
        await reel.activate(url: url, active: true, autoplay: false, haptics: false)
        await player.seek(to: CMTime(seconds: 3, preferredTimescale: 600))
        let origin = player.currentTime().seconds
        reel.beginScrub(fraction: 0.8)
        reel.updateScrub(fraction: 0.4)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(player.currentTime().seconds, origin, accuracy: 0.06)
        reel.endScrub(cancelled: true)
        XCTAssertEqual(player.currentTime().seconds, origin, accuracy: 0.06)
        XCTAssertEqual(reel.elapsed, origin, accuracy: 0.06)
        XCTAssertEqual(player.rate, 0); XCTAssertFalse(reel.isPlaying)

        reel.beginScrub(fraction: 0.65)
        let target = reel.duration * 0.65
        reel.endScrub(cancelled: false)
        try await assertSeekCompleted(player, near: target, rate: 0)
        XCTAssertFalse(reel.isPlaying, "A previously paused video stays paused after the committed seek.")

        await reel.activate(url: url, active: true, autoplay: true, haptics: false)
        reel.beginScrub(fraction: 0.25)
        reel.endScrub(cancelled: false)
        reel.suspend()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(player.rate, 0)
        XCTAssertFalse(reel.isPlaying, "A pending release seek must not resume after leaving the reel.")
    }

    func testRapidReleaseReacquireRetainsResumeIntentButExplicitPauseClearsIt() async throws {
        let url = try videos()[0], reel = ReelPlayback()
        defer { reel.dispose() }
        await reel.prepare(url: url)
        await reel.activate(url: url, active: true, autoplay: true, haptics: false)
        let player = try XCTUnwrap(reel.player)
        reel.beginScrub(fraction: 0.2)
        reel.endScrub(cancelled: false)
        // Reacquire synchronously before the first release completion can run
        // on MainActor; beginScrub cancels that pending seek and its old token.
        reel.beginScrub(fraction: 0.6)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertTrue(reel.scrubbing)
        XCTAssertEqual(player.rate, 0, "The superseded release must not resume during a new scrub.")
        XCTAssertFalse(reel.isPlaying)
        let resumedTarget = reel.duration * 0.6
        reel.endScrub(cancelled: false)
        try await assertSeekCompleted(player, near: resumedTarget, rate: 1)
        XCTAssertTrue(reel.isPlaying, "The final release inherits the original playing intent.")

        reel.beginScrub(fraction: 0.3)
        reel.endScrub(cancelled: false)
        reel.pause()
        reel.beginScrub(fraction: 0.7)
        let pausedTarget = reel.duration * 0.7
        reel.endScrub(cancelled: false)
        try await assertSeekCompleted(player, near: pausedTarget, rate: 0)
        XCTAssertFalse(reel.isPlaying, "An explicit pause clears pending resume intent before reacquisition.")
    }

    private func assertSeekCompleted(_ player: AVPlayer, near target: Double, rate: Float,
                                     file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = Date().addingTimeInterval(4)
        while (abs(player.currentTime().seconds - target) > 0.25 || player.rate != rate), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(player.currentTime().seconds, target, accuracy: 0.4, file: file, line: line)
        XCTAssertEqual(player.rate, rate, file: file, line: line)
    }

    func testCenterHoldPausesAndSideHoldDoublesActualPlayerThenCancellationStaysPaused() async throws {
        let url = try videos()[0], reel = ReelPlayback()
        defer { reel.dispose() }
        await reel.prepare(url: url)
        await reel.activate(url: url, active: true, autoplay: true, haptics: false)
        let player = try XCTUnwrap(reel.player)
        reel.holdCenter(true)
        XCTAssertFalse(reel.isPlaying); XCTAssertEqual(player.rate, 0)
        reel.holdCenter(false)
        XCTAssertTrue(reel.isPlaying); XCTAssertEqual(player.rate, 1)
        reel.boost(true); XCTAssertEqual(player.rate, 2)
        reel.boost(false); XCTAssertEqual(player.rate, 1)
        reel.holdCenter(true); reel.suspend(); reel.holdCenter(false)
        XCTAssertFalse(reel.isPlaying); XCTAssertFalse(reel.holdingPause)
        XCTAssertEqual(player.rate, 0)
    }

    func testPreviewTracksFingerAndRemainsWithinTrackAtBothEdges() {
        XCTAssertEqual(ReelPreviewLayout.center(fraction: 0.5, trackWidth: 320, previewWidth: 80), 160)
        XCTAssertEqual(ReelPreviewLayout.center(fraction: 0.01, trackWidth: 320, previewWidth: 80), 40)
        XCTAssertEqual(ReelPreviewLayout.center(fraction: 0.99, trackWidth: 320, previewWidth: 80), 280)
    }
}
