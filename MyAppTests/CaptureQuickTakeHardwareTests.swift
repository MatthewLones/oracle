import AVFoundation
import UIKit
import XCTest
@testable import MyApp

/// Hardware graph coverage, not a substitute for a physical hold/pinch gesture.
/// The generated photo/movie remain temporary and are never added to the journal.
@MainActor
final class CaptureQuickTakeHardwareTests: XCTestCase {
    func testPhotoGraphCapturesStillThenQuickTakeWithAudioAndCameraFlip() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Requires physical camera and microphone capture outputs.")
        #else
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw XCTSkip("Camera and microphone must already be authorized.")
        }
        let camera = CaptureCamera()
        defer {
            camera.stop()
            if let movie = camera.capturedMovie { try? FileManager.default.removeItem(at: movie) }
        }
        await camera.start(video: false)
        for _ in 0..<200 where !camera.ready && camera.error == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(camera.ready, camera.error ?? "Photo camera did not become ready.")
        guard camera.ready else { return }
        let revision = camera.previewRevision
        camera.takePhoto()
        for _ in 0..<200 where camera.capturedPhoto == nil && camera.error == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(camera.capturedPhoto, camera.error ?? "Photo graph did not produce a still.")
        camera.capturedPhoto = nil
        await camera.startQuickTakeRecording()
        XCTAssertTrue(camera.isRecording, camera.error ?? "Photo QuickTake did not begin.")
        XCTAssertEqual(camera.previewRevision, revision, "QuickTake must not replace the preview while a touch is held.")
        try await Task.sleep(for: .milliseconds(500))
        camera.setZoomFactor(2)
        await camera.flip(video: false)
        await camera.waitForPendingOperations()
        try await Task.sleep(for: .milliseconds(500))
        camera.stopRecording()
        for _ in 0..<250 where camera.capturedMovie == nil && camera.error == nil { try await Task.sleep(for: .milliseconds(20)) }
        let movie = try XCTUnwrap(camera.capturedMovie, camera.error ?? "QuickTake did not finalize.")
        let asset = AVURLAsset(url: movie)
        let videos = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videos.count, 1)
        XCTAssertEqual(audio.count, 1)
        let duration = try await asset.load(.duration)
        XCTAssertGreaterThan(duration.seconds, 0.6)
        XCTAssertEqual(camera.previewRevision, revision)
        #endif
    }
}
