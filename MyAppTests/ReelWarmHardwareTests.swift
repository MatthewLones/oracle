import AVFoundation
import SwiftUI
import UIKit
import XCTest
@testable import MyApp

/// Measures an actual rendered AVPlayerLayer on the phone, without resetting or
/// editing its journal and without claiming to automate a person's swipe.
@MainActor final class ReelWarmHardwareTests: XCTestCase {
    func testPhysicalScrubFreezesThePlayerUntilRelease() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Exercises the physical decoder and seek completion.")
        #else
        let url = try XCTUnwrap(MediaLibrary.shared.url(for: "Accounts/tristan/reflection-2026-12-03.mp4"))
        let reel = ReelPlayback()
        defer { reel.dispose() }
        await reel.prepare(url: url)
        let player = try XCTUnwrap(reel.player)
        await player.seek(to: CMTime(seconds: 3, preferredTimescale: 600))
        await reel.activate(url: url, active: true, autoplay: true, haptics: false)
        reel.beginScrub(fraction: 0.2)
        let origin = player.currentTime().seconds
        for fraction in [0.8, 0.3, 0.65] {
            reel.updateScrub(fraction: fraction)
            try await Task.sleep(for: .milliseconds(80))
            XCTAssertEqual(player.currentTime().seconds, origin, accuracy: 0.06)
            XCTAssertEqual(player.rate, 0)
        }
        let target = reel.duration * 0.65
        XCTAssertEqual(reel.previewTime, target, accuracy: 0.001)
        XCTAssertNotNil(reel.preview)
        reel.endScrub(cancelled: false)
        let deadline = Date().addingTimeInterval(3)
        while (abs(player.currentTime().seconds - target) > 0.25 || player.rate == 0), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(player.currentTime().seconds, target, accuracy: 0.4)
        XCTAssertEqual(player.rate, 1)
        XCTAssertTrue(reel.isPlaying)
        #endif
    }

    func testPreparedAdjacentReelRendersPromptlyOnPhysicalDevice() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Physical decoder/display latency is measured on the iPhone.")
        #else
        let storeURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "state.json")
        defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: storeURL)
        let photos = ["tristan-reflection-2026-12-03", "jiv-reflection-2026-12-03"].compactMap { store.photo($0) }
        XCTAssertEqual(photos.count, 2)
        let urls = try photos.map { try XCTUnwrap(MediaLibrary.shared.url(for: $0.filename)) }
        let pool = ReelPlaybackPool()
        defer { pool.suspendAll(); pool.clear() }
        await pool.updateWindow(orderedURLs: urls, focused: urls[0])
        let next = pool.playback(for: urls[1])
        XCTAssertTrue(next.prepared); XCTAssertTrue(next.prerolled)
        XCTAssertNotNil(next.firstFrame)
        let warmed = try XCTUnwrap(next.player)
        let host = UIHostingController(rootView: InlineJournalMedia(photo: photos[1], active: true,
            autoplay: true, reelControls: true, reelPlayback: next).environment(store).environment(\.scenePhase, .active))
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow))
        let parent = try XCTUnwrap(window.rootViewController)
        let start = Date()
        parent.addChild(host); parent.view.addSubview(host.view)
        host.view.frame = parent.view.bounds; host.didMove(toParent: parent)
        defer {
            host.willMove(toParent: nil); host.view.removeFromSuperview(); host.removeFromParent()
        }
        for _ in 0..<100 where !next.displayedFrame { try await Task.sleep(for: .milliseconds(10)) }
        let elapsed = Date().timeIntervalSince(start)
        print("RETRO_WARM_REEL_FIRST_RENDER_SECONDS=\(elapsed)")
        for _ in 0..<100 where warmed.rate == 0 || warmed.currentTime().seconds < 0.025 {
            try await Task.sleep(for: .milliseconds(10))
        }
        print("RETRO_WARM_REEL_PLAYING_SECONDS=\(Date().timeIntervalSince(start))")
        XCTAssertTrue(next.player === warmed, "Focusing must reuse the actually prepared player.")
        XCTAssertTrue(next.displayedFrame, "The physical AVPlayerLayer must produce a visible frame.")
        XCTAssertLessThan(elapsed, 1, "A warm player must not wait through a new source load on focus.")
        XCTAssertGreaterThan(warmed.rate, 0)
        XCTAssertGreaterThan(warmed.currentTime().seconds, 0.025, "The rendered warm reel must actually advance playback.")
        #endif
    }
}
