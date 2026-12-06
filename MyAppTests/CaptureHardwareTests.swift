import AVFoundation
import UIKit
import SwiftUI
import XCTest
@testable import MyApp

/// Physical preview connections are unavailable in Simulator. These tests never
/// reset the journal or publish captured media; the short test movie is deleted.
@MainActor
final class CaptureHardwareTests: XCTestCase {
    private func requireCamera() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Physical camera/preview lifecycle requires an iPhone.")
        #else
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw XCTSkip("Camera and microphone must already be authorized.")
        }
        #endif
    }

    private func withPreview(_ camera: CaptureCamera,
                             perform: (PreviewHostState, UIHostingController<PreviewHost>) async throws -> Void) async throws {
        let state = PreviewHostState()
        let host = UIHostingController(rootView: PreviewHost(camera: camera, state: state))
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow))
        let parent = try XCTUnwrap(window.rootViewController)
        parent.addChild(host)
        parent.view.addSubview(host.view)
        host.view.frame = parent.view.bounds
        host.didMove(toParent: parent)
        defer {
            camera.stop()
            host.willMove(toParent: nil)
            host.view.removeFromSuperview()
            host.removeFromParent()
        }
        try await perform(state, host)
    }

    private func waitForPreview(_ host: UIHostingController<PreviewHost>) async throws {
        func find(in view: UIView) -> CameraPreviewSurface.PreviewView? {
            if let preview = view as? CameraPreviewSurface.PreviewView { return preview }
            return view.subviews.lazy.compactMap { find(in: $0) }.first
        }
        for _ in 0..<150 {
            if let view = find(in: host.view) {
                let primary = view.primary == .back ? view.back : view.front
                if primary.isPreviewing { return }
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("The physical camera preview did not become visible.")
        throw CaptureFailure.unavailable
    }

    private func start(_ camera: CaptureCamera, video: Bool) async throws {
        await camera.start(video: video)
        await camera.waitForPendingOperations()
        for _ in 0..<100 where !camera.ready && camera.error == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(camera.ready, camera.error ?? "Camera did not become ready.")
        if !camera.ready { throw CaptureFailure.unavailable }
    }

    func testRecordPreviewCanBeReleasedDuringStop() async throws {
        try requireCamera()
        let camera = CaptureCamera()
        try await withPreview(camera) { state, host in
            for _ in 0..<4 {
                state.visible = true
                try await start(camera, video: true)
                try await waitForPreview(host)
                camera.stop()
                state.visible = false
                try await Task.sleep(for: .milliseconds(200))
                await camera.waitForPendingOperations()
            }
        }
    }
    func testFrontCameraWarmStartupIsPrompt() async throws {
        try requireCamera()
        let camera = CaptureCamera()
        camera.prepare()
        await camera.waitForPendingOperations()
        try await withPreview(camera) { _, host in
            let tapped = ProcessInfo.processInfo.systemUptime
            try await start(camera, video: true)
            try await waitForPreview(host)
            let latency = ProcessInfo.processInfo.systemUptime - tapped
            print("Oracle front camera preview startup: \(latency) seconds")
            XCTAssertEqual(camera.position, .front)
            XCTAssertLessThan(latency, 2.5)
        }
    }

    func testSwitchingRecordAndPhotoKeepsVisiblePreview() async throws {
        try requireCamera()
        let camera = CaptureCamera()
        try await withPreview(camera) { _, host in
            for video in [true, false, true, false, true] {
                camera.stop()
                try await start(camera, video: video)
                try await waitForPreview(host)
            }
        }
    }

    func testImmediateRecordAndZoomRetainTheLatestGesture() async throws {
        try requireCamera()
        let camera = CaptureCamera()
        try await withPreview(camera) { _, _ in
            camera.prepare()
            camera.setZoomFactor(1.8)
            try await start(camera, video: true)
            camera.startRecording() // Deliberately do not wait for the first preview frame.
            camera.prepare() // A late warm-up must never reset an active session.
            for zoom: CGFloat in [2.4, 1.3, 2.1, 1.6] { camera.setZoomFactor(zoom) }
            await camera.waitForPendingOperations()
            XCTAssertEqual(camera.zoomFactor, 1.6, accuracy: 0.05)
            try await Task.sleep(for: .milliseconds(900))
            XCTAssertEqual(camera.zoomFactor, 1.6, accuracy: 0.05)
            let applied = await camera.currentDeviceZoomFactor()
            XCTAssertEqual(try XCTUnwrap(applied), 1.6, accuracy: 0.05)
            camera.stopRecording()
            for _ in 0..<100 where camera.capturedMovie == nil && camera.error == nil { try await Task.sleep(for: .milliseconds(60)) }
            XCTAssertNil(camera.error)
            let url = try XCTUnwrap(camera.capturedMovie)
            defer { try? FileManager.default.removeItem(at: url) }
            let duration = try await AVURLAsset(url: url).load(.duration).seconds
            XCTAssertGreaterThan(duration, 0.3)
        }
    }
    func testStoppedVideoCanReleasePreviewAndRetake() async throws {
        try requireCamera()
        let camera = CaptureCamera()
        try await withPreview(camera) { state, host in
            try await start(camera, video: true)
            try await waitForPreview(host)
            camera.startRecording()
            camera.setZoomFactor(2)
            await camera.waitForPendingOperations()
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertGreaterThan(camera.zoomFactor, 1)
            await camera.flip(video: true)
            camera.setDualEnabled(true)
            camera.setZoomFactor(1)
            await camera.waitForPendingOperations()
            try await Task.sleep(for: .milliseconds(700))
            XCTAssertEqual(camera.zoomFactor, 1, accuracy: 0.05)
            camera.stopRecording()
            for _ in 0..<250 where camera.capturedMovie == nil && camera.error == nil {
                try await Task.sleep(for: .milliseconds(20))
            }
            let movie = try XCTUnwrap(camera.capturedMovie, camera.error ?? "Video did not finalize.")
            defer { try? FileManager.default.removeItem(at: movie) }
            camera.stop()
            state.visible = false
            try await Task.sleep(for: .milliseconds(200))
            await camera.waitForPendingOperations()
            let asset = AVURLAsset(url: movie)
            let videos = try await asset.loadTracks(withMediaType: .video)
            let audio = try await asset.loadTracks(withMediaType: .audio)
            XCTAssertEqual(videos.count, 1)
            XCTAssertEqual(audio.count, 1)
            state.visible = true
            try await start(camera, video: true)
            try await waitForPreview(host)
            camera.stop()
            state.visible = false
            try await Task.sleep(for: .milliseconds(200))
            await camera.waitForPendingOperations()
        }
    }

}

@MainActor
private final class PreviewHostState: ObservableObject {
    @Published var visible = true
}

private struct PreviewHost: View {
    let camera: CaptureCamera
    @ObservedObject var state: PreviewHostState
    var body: some View {
        Group {
            if state.visible { CameraPreview(camera: camera).frame(width: 180, height: 320) }
            else { Color.clear }
        }
    }
}
