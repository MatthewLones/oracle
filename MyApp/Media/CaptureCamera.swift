import AVFoundation
import Observation
import SwiftUI
import UIKit

private final class CaptureGeneration: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func advance() -> Int { lock.lock(); defer { lock.unlock() }; value += 1; return value }
    func current() -> Int { lock.lock(); defer { lock.unlock() }; return value }
    func matches(_ generation: Int) -> Bool { current() == generation }
}


/// A short-lived transfer retains UI-created preview layers until the capture queue attaches them.
/// After attachment, session/layer connection mutations remain confined to that queue.
private struct CapturePreviewTransfer: @unchecked Sendable {
    let back: AVCaptureVideoPreviewLayer
    let front: AVCaptureVideoPreviewLayer
}

/// Capture configuration, sample delivery, and movie writing share one serial queue.
/// Switching the visible camera never restarts the movie writer or its microphone connection.
@Observable
final class CaptureCamera: NSObject, @unchecked Sendable, AVCapturePhotoCaptureDelegate,
                           AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "journal.camera", qos: .userInitiated)
    private let requests = CaptureGeneration()
    private let zoomRequests = CaptureGeneration()
    @ObservationIgnored private var requestedZoom: CGFloat = 1
    private let photoOutput = AVCapturePhotoOutput()
    @ObservationIgnored private var session = AVCaptureSession()
    @ObservationIgnored private var videoInputs: [AVCaptureDevice.Position: AVCaptureDeviceInput] = [:]
    @ObservationIgnored private var videoPorts: [AVCaptureDevice.Position: AVCaptureInput.Port] = [:]
    @ObservationIgnored private var videoOutputs: [AVCaptureDevice.Position: AVCaptureVideoDataOutput] = [:]
    @ObservationIgnored private var audioOutput: AVCaptureAudioDataOutput?
    @ObservationIgnored private var latestFrames: [AVCaptureDevice.Position: CVPixelBuffer] = [:]
    @ObservationIgnored private var activePosition: AVCaptureDevice.Position = .front
    @ObservationIgnored private var multiCamRequested = false
    @ObservationIgnored private var split = false
    @ObservationIgnored private var configuredVideo: Bool?
    @ObservationIgnored private var lease: UUID?
    @ObservationIgnored private var writer: CaptureMovieWriter?
    @ObservationIgnored private var writerGeneration = 0
    @ObservationIgnored private var photoRequests: [Int64: Int] = [:]
    // Keep the layers alive until their queued disconnect has committed. SwiftUI
    // may release its UIView before that work reaches the capture queue.
    @ObservationIgnored private var backPreview: AVCaptureVideoPreviewLayer?
    @ObservationIgnored private var frontPreview: AVCaptureVideoPreviewLayer?
    @ObservationIgnored private var previewID: UUID?
    @ObservationIgnored private var expectedPreviewRevision = 0
    @ObservationIgnored private var previewConnections: [AVCaptureConnection] = []
    @ObservationIgnored private var sessionObservers: [NSObjectProtocol] = []

    @MainActor var ready = false
    @MainActor private var startedVideo: Bool?
    @MainActor private var isStarting = false
    @MainActor var isRecording = false
    @MainActor var isFinishing = false
    @MainActor var isCapturing = false
    @MainActor var supportsDual = false
    @MainActor var dualEnabled = false
    @MainActor var position: AVCaptureDevice.Position = .front
    @MainActor var previewRevision = 0
    @MainActor var zoomFactor: CGFloat = 1
    @MainActor var error: String?
    @MainActor var capturedPhoto: Data?
    @MainActor var capturedMovie: URL?
    @MainActor var resultID = UUID()

    @MainActor
    func start(video: Bool) async {
        if ready && startedVideo == video { return }
        guard !isStarting else { return }
        guard !Task.isCancelled, UIApplication.shared.applicationState != .background else { return }
        isStarting = true
        var scheduled = false
        defer { if !scheduled { isStarting = false } }
        let generation = requests.advance()
        ready = false
        error = nil
        guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) != nil else {
            error = "The camera isn't available on this device."
            return
        }
        let cameraAllowed = await Self.permission(for: .video)
        guard !Task.isCancelled, requests.matches(generation) else { return }
        guard cameraAllowed else { error = "Allow camera access in Settings to take photos and videos."; return }
        if video {
            let microphoneAllowed = await Self.permission(for: .audio)
            guard !Task.isCancelled, requests.matches(generation) else { return }
            guard microphoneAllowed else { error = "Allow microphone access in Settings to record video with sound."; return }
        }
        scheduled = true
        queue.async { [weak self] in
            guard let self, self.requests.matches(generation) else { return }
            do {
                if self.configuredVideo != video {
                    self.tearDownSession()
                    try self.configure(video: video)
                    self.configuredVideo = video
                }
                guard self.requests.matches(generation) else { self.tearDownSession(); return }
                if (video || self.audioOutput != nil), self.lease == nil { self.lease = try CaptureAudioSession.shared.acquireOnCaptureQueue() }
                self.connectPreviews()
                self.observeSession(generation: generation)
                if !self.session.isRunning { self.session.startRunning() }
                guard self.requests.matches(generation) else { self.tearDownSession(); return }
                let dual = video && AVCaptureMultiCamSession.isMultiCamSupported
                let running = self.session.isRunning
                let zoom = self.applyZoom(self.requestedZoom)
                let zoomRevision = self.zoomRequests.current()
                let previewRevision = self.expectedPreviewRevision
                DispatchQueue.main.async {
                    guard self.requests.matches(generation) else { return }
                    self.previewRevision = previewRevision
                    self.ready = running
                    self.isStarting = false
                    self.startedVideo = video
                    if self.zoomRequests.matches(zoomRevision) { self.zoomFactor = zoom }
                    self.supportsDual = dual
                    self.dualEnabled = self.split
                    if !self.ready { self.error = "The camera couldn't start. Please try again." }
                }
            } catch {
                self.tearDownSession()
                let previewRevision = self.expectedPreviewRevision
                DispatchQueue.main.async {
                    guard self.requests.matches(generation) else { return }
                    self.previewRevision = previewRevision
                    self.error = error.localizedDescription
                    self.isStarting = false
                    self.isRecording = false
                    self.isFinishing = false
                }
            }
        }
    }

    @MainActor private static func permission(for type: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: type)
        default: false
        }
    }

    private func configure(video: Bool) throws {
        if video, multiCamRequested, AVCaptureMultiCamSession.isMultiCamSupported {
            do { try buildSession(video: true, multi: true); return }
            catch { tearDownSession() }
        }
        try buildSession(video: video, multi: false)
    }

    private func buildSession(video: Bool, multi: Bool) throws {
        let candidate: AVCaptureSession = multi ? AVCaptureMultiCamSession() : AVCaptureSession()
        session = candidate
        candidate.automaticallyConfiguresApplicationAudioSession = false
        candidate.beginConfiguration()
        do {
            if !multi { candidate.sessionPreset = candidate.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high }
            let positions: [AVCaptureDevice.Position] = multi ? [.back, .front] : [activePosition]
            for position in positions {
                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else {
                    throw CaptureFailure.unavailable
                }
                if multi { try selectMultiCamFormat(device) }
                let input = try AVCaptureDeviceInput(device: device)
                guard candidate.canAddInput(input) else { throw CaptureFailure.unavailable }
                candidate.addInputWithNoConnections(input)
                guard let port = input.ports.first(where: { $0.mediaType == .video }) else { throw CaptureFailure.unavailable }
                videoInputs[position] = input
                videoPorts[position] = port
                // Photo keeps a video-capable graph warm for QuickTake. Starting
                // a hold never replaces the preview or the acquired shutter view.
                do {
                    let output = AVCaptureVideoDataOutput()
                    output.alwaysDiscardsLateVideoFrames = true
                    output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
                    output.setSampleBufferDelegate(self, queue: queue)
                    guard candidate.canAddOutput(output) else { throw CaptureFailure.unavailable }
                    candidate.addOutputWithNoConnections(output)
                    try connect(port: port, output: output)
                    videoOutputs[position] = output
                }
            }
            if video { try connectMicrophone() }
            else {
                guard candidate.canAddOutput(photoOutput), let port = videoPorts[activePosition] else { throw CaptureFailure.unavailable }
                candidate.addOutputWithNoConnections(photoOutput)
                try connect(port: port, output: photoOutput)
            }
            candidate.commitConfiguration()
        } catch {
            candidate.commitConfiguration()
            throw error
        }
        _ = applyZoom(requestedZoom)
        if let multi = candidate as? AVCaptureMultiCamSession,
           multi.hardwareCost > 1 || multi.systemPressureCost > 1 { throw CaptureFailure.unavailable }
    }

    /// Only called on the serial capture queue inside a session configuration.
    /// Photo requests microphone access on its first QuickTake hold, not on entry.
    private func connectMicrophone() throws {
        guard audioOutput == nil else { return }
        guard let microphone = AVCaptureDevice.default(for: .audio) else { throw CaptureFailure.unavailable }
        let input = try AVCaptureDeviceInput(device: microphone)
        let output = AVCaptureAudioDataOutput()
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw CaptureFailure.unavailable }
        session.addInputWithNoConnections(input)
        session.addOutputWithNoConnections(output)
        let connection = AVCaptureConnection(inputPorts: input.ports.filter { $0.mediaType == .audio }, output: output)
        guard session.canAddConnection(connection) else {
            session.removeOutput(output); session.removeInput(input)
            throw CaptureFailure.unavailable
        }
        session.addConnection(connection)
        audioOutput = output
    }

    @MainActor
    func startQuickTakeRecording() async {
        guard ready, !isRecording, !isCapturing, !isFinishing else { return }
        let generation = requests.current()
        let microphoneAllowed = await Self.permission(for: .audio)
        guard !Task.isCancelled, requests.matches(generation), ready else { return }
        guard microphoneAllowed else {
            error = "Allow microphone access in Settings to record video with sound."
            return
        }
        let prepared: Bool = await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self, self.requests.matches(generation) else { continuation.resume(returning: false); return }
                do {
                    if self.lease == nil { self.lease = try CaptureAudioSession.shared.acquireOnCaptureQueue() }
                    self.session.beginConfiguration()
                    do { try self.connectMicrophone(); self.session.commitConfiguration() }
                    catch { self.session.commitConfiguration(); throw error }
                    continuation.resume(returning: !self.videoOutputs.isEmpty && self.audioOutput != nil)
                } catch {
                    DispatchQueue.main.async {
                        if self.requests.matches(generation) { self.error = error.localizedDescription }
                    }
                    continuation.resume(returning: false)
                }
            }
        }
        guard prepared, !Task.isCancelled, requests.matches(generation), ready else { return }
        startRecording()
    }

    private func observeSession(generation: Int) {
        sessionObservers.forEach { NotificationCenter.default.removeObserver($0) }
        sessionObservers = []
        let candidate = session
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification,
                     AVCaptureSession.interruptionEndedNotification] {
            let observer = NotificationCenter.default.addObserver(forName: name, object: candidate, queue: nil) { [weak self, weak candidate] notification in
                guard let self, let candidate else { return }
                self.queue.async {
                    guard self.session === candidate, self.requests.matches(generation) else { return }
                    if name == AVCaptureSession.interruptionEndedNotification {
                        if !candidate.isRunning { candidate.startRunning() }
                        let running = candidate.isRunning
                        DispatchQueue.main.async {
                            guard self.requests.matches(generation) else { return }
                            self.ready = running
                            if running { self.error = nil }
                        }
                    } else {
                        let error = (notification.userInfo?[AVCaptureSessionErrorKey] as? Error) ?? CaptureFailure.interrupted
                        self.failRecording(error, generation: generation)
                        DispatchQueue.main.async {
                            guard self.requests.matches(generation) else { return }
                            self.ready = false
                            self.error = error.localizedDescription
                        }
                    }
                }
            }
            sessionObservers.append(observer)
        }
    }

    private func selectMultiCamFormat(_ device: AVCaptureDevice) throws {
        let supported = device.formats.filter { format in
            format.isMultiCamSupported
                && format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }
        }
        let preferred = supported.filter { format in
            let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            return dimensions.width <= 1280 && dimensions.height <= 720
        }
        // Prefer 720p; devices with only larger MultiCam formats may still fit the runtime budget.
        let format: AVCaptureDevice.Format?
        if !preferred.isEmpty {
            format = preferred.max(by: { Self.pixelCount($0) < Self.pixelCount($1) })
        } else { format = supported.min(by: { Self.pixelCount($0) < Self.pixelCount($1) }) }
        guard let format else { throw CaptureFailure.unavailable }
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        device.activeFormat = format
        device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
        device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
    }

    private static func pixelCount(_ format: AVCaptureDevice.Format) -> Int64 {
        let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        return Int64(dimensions.width) * Int64(dimensions.height)
    }

    private func connect(port: AVCaptureInput.Port, output: AVCaptureOutput) throws {
        let connection = AVCaptureConnection(inputPorts: [port], output: output)
        guard session.canAddConnection(connection) else { throw CaptureFailure.unavailable }
        session.addConnection(connection)
        Self.orient(connection)
    }

    private static func orient(_ connection: AVCaptureConnection) {
        if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
    }

    nonisolated static func zoomForDrag(_ distance: CGFloat, origin: CGFloat) -> CGFloat {
        min(6, max(1, origin * pow(2, distance / 140)))
    }

    @MainActor
    func setZoomFactor(_ value: CGFloat) {
        guard value.isFinite else { return }
        let intent = min(6, max(1, value))
        let revision = zoomRequests.advance()
        // A gesture reads the latest intent, never a delayed startup snapshot.
        zoomFactor = intent
        queue.async { [weak self] in
            guard let self, self.zoomRequests.matches(revision) else { return }
            self.requestedZoom = intent
            let actual = self.applyZoom(intent)
            DispatchQueue.main.async {
                if self.zoomRequests.matches(revision) { self.zoomFactor = actual }
            }
        }
    }

    private func applyZoom(_ value: CGFloat) -> CGFloat {
        var activeZoom = value
        for (position, input) in videoInputs {
            let device = input.device
            let zoom = min(max(device.minAvailableVideoZoomFactor, value), min(6, device.maxAvailableVideoZoomFactor))
            do {
                try device.lockForConfiguration()
                device.cancelVideoZoomRamp()
                device.videoZoomFactor = zoom
                device.unlockForConfiguration()
                if position == activePosition { activeZoom = zoom }
            } catch { continue }
        }
        return activeZoom
    }


    @MainActor
    func flip(video: Bool) async {
        guard ready, !isCapturing, !isFinishing else { return }
        let generation = requests.current()
        queue.async { [weak self] in
            guard let self, self.requests.matches(generation) else { return }
            let destination: AVCaptureDevice.Position = self.activePosition == .back ? .front : .back
            do {
                if self.videoInputs.count < 2 { try self.replaceSingleCamera(with: destination, video: video) }
                self.activePosition = destination
                let zoom = self.applyZoom(self.requestedZoom)
                let zoomRevision = self.zoomRequests.current()
                DispatchQueue.main.async {
                    if self.requests.matches(generation) { self.position = destination; if self.zoomRequests.matches(zoomRevision) { self.zoomFactor = zoom } }
                }
            } catch { DispatchQueue.main.async { if self.requests.matches(generation) { self.error = error.localizedDescription } } }
        }
    }

    private func replaceSingleCamera(with position: AVCaptureDevice.Position, video: Bool) throws {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let old = videoInputs[activePosition] else { throw CaptureFailure.unavailable }
        let replacement = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        disconnectPreviewLayers()
        session.removeInput(old)
        guard session.canAddInput(replacement) else {
            session.addInputWithNoConnections(old)
            if let port = old.ports.first(where: { $0.mediaType == .video }) {
                if let output = videoOutputs[activePosition] { try? connect(port: port, output: output) }
                if !video { try? connect(port: port, output: photoOutput) }
            }
            connectPreviews()
            throw CaptureFailure.unavailable
        }
        session.addInputWithNoConnections(replacement)
        guard let port = replacement.ports.first(where: { $0.mediaType == .video }) else { throw CaptureFailure.unavailable }
        videoInputs = [position: replacement]
        videoPorts = [position: port]
        latestFrames = [:]
        if let output = videoOutputs.values.first {
            videoOutputs = [position: output]
            try connect(port: port, output: output)
        }
        if !video { try connect(port: port, output: photoOutput) }
        connectPreviews()
    }

    @MainActor
    func setDualEnabled(_ enabled: Bool) {
        guard supportsDual, !isFinishing else { return }
        let generation = requests.current()
        queue.async { [weak self] in
            guard let self, self.requests.matches(generation) else { return }
            do {
                if enabled, self.videoInputs.count < 2 {
                    self.tearDownSession(); self.multiCamRequested = true
                    try self.configure(video: true); self.configuredVideo = true
                    self.lease = try CaptureAudioSession.shared.acquireOnCaptureQueue()
                    self.connectPreviews(); self.observeSession(generation: generation); self.session.startRunning()
                }
                self.split = enabled && self.videoInputs.count == 2
                let split = self.split, running = self.session.isRunning, revision = self.expectedPreviewRevision
                DispatchQueue.main.async {
                    if self.requests.matches(generation) {
                        self.dualEnabled = split; self.ready = running
                        self.previewRevision = revision
                    }
                }
            } catch { DispatchQueue.main.async { self.error = error.localizedDescription } }
        }
    }

    /// Build the front-camera graph only after permission was previously granted.
    /// Nothing runs or records until start() is called from the camera button.
    @MainActor func prepare() {
        guard !isStarting, !ready, !isRecording, !isFinishing else { return }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
        let generation = requests.current()
        queue.async { [weak self] in
            guard let self, self.requests.matches(generation), !self.session.isRunning, self.writer == nil else { return }
            do {
                self.split = false
                DispatchQueue.main.async { self.dualEnabled = false }
                if self.activePosition != .front {
                    if self.videoInputs.count == 1 { try self.replaceSingleCamera(with: .front, video: true) }
                    self.activePosition = .front
                    DispatchQueue.main.async { self.position = .front }
                }
                if self.configuredVideo == nil { try self.configure(video: true); self.configuredVideo = true }
            }
            catch { self.tearDownSession() }
        }
    }

    @MainActor
    func takePhoto() {
        guard ready, !isCapturing, !isRecording, !isFinishing else { return }
        error = nil
        isCapturing = true
        let generation = requests.current()
        queue.async { [weak self] in
            guard let self, self.requests.matches(generation) else { return }
            let settings = AVCapturePhotoSettings()
            self.photoRequests[settings.uniqueID] = generation
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    @MainActor
    func startRecording() {
        guard ready, !isRecording, !isFinishing else { return }
        error = nil
        isRecording = true
        let generation = requests.current()
        queue.async { [weak self] in
            guard let self, self.requests.matches(generation) else { return }
            do {
                guard !self.videoOutputs.isEmpty, self.audioOutput != nil else { throw CaptureFailure.unavailable }
                let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("mov")
                self.writer = try CaptureMovieWriter(url: url)
                self.writerGeneration = generation
            } catch { self.failRecording(error, generation: generation) }
        }
    }

    @MainActor
    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        isFinishing = true
        let generation = requests.current()
        queue.async { [weak self] in self?.finishRecording(generation: generation) }
    }

    private func finishRecording(generation: Int) {
        guard requests.matches(generation) else { return }
        guard let writer else {
            DispatchQueue.main.async { if self.requests.matches(generation) { self.isFinishing = false } }
            return
        }
        self.writer = nil
        writer.finish { [weak self] result in
            guard let self else { if case .success(let url) = result { try? FileManager.default.removeItem(at: url) }; return }
            guard self.requests.matches(generation) else {
                if case .success(let url) = result { try? FileManager.default.removeItem(at: url) }
                return
            }
            DispatchQueue.main.async {
                guard self.requests.matches(generation) else {
                    if case .success(let url) = result { try? FileManager.default.removeItem(at: url) }
                    return
                }
                self.isFinishing = false
                switch result {
                case .success(let url): self.capturedMovie = url; self.resultID = UUID()
                case .failure(let error): self.error = error.localizedDescription
                }
            }
        }
    }

    private func failRecording(_ error: Error, generation: Int) {
        photoRequests = photoRequests.filter { $0.value != generation }
        if writerGeneration == generation { writer?.cancel(); writer = nil }
        guard requests.matches(generation) else { return }
        DispatchQueue.main.async {
            guard self.requests.matches(generation) else { return }
            self.isRecording = false
            self.isFinishing = false
            self.isCapturing = false
            self.error = error.localizedDescription
        }
    }

    @MainActor
    func stop() {
        _ = requests.advance()
        ready = false
        isStarting = false
        isRecording = false
        isFinishing = false
        isCapturing = false
        queue.async { [weak self] in
            guard let self else { return }
            self.writer?.cancel()
            self.writer = nil
            self.photoRequests = [:]
            if self.session.isRunning { self.session.stopRunning() }
            if let lease = self.lease { CaptureAudioSession.shared.release(lease); self.lease = nil }
        }
    }

    func currentDeviceZoomFactor() async -> CGFloat? {
        await withCheckedContinuation { reply in
            queue.async { [weak self] in
                guard let self else { reply.resume(returning: nil); return }
                reply.resume(returning: self.videoInputs[self.activePosition]?.device.videoZoomFactor)
            }
        }
    }

    /// Await queued capture work without blocking the main actor or preview teardown.
    func waitForPendingOperations() async {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume() }
        }
    }

    private func tearDownSession() {
        if session.isRunning { session.stopRunning() }
        if let lease { CaptureAudioSession.shared.release(lease); self.lease = nil }
        sessionObservers.forEach { NotificationCenter.default.removeObserver($0) }
        sessionObservers = []
        session.beginConfiguration()
        disconnectPreviewLayers()
        session.connections.forEach { session.removeConnection($0) }
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        session.commitConfiguration()
        // FigCaptureSession detachment can outlive this configuration commit.
        // Never bind these retired layers to the replacement capture session.
        backPreview = nil; frontPreview = nil; previewID = nil
        expectedPreviewRevision += 1
        videoInputs = [:]; videoPorts = [:]; videoOutputs = [:]; audioOutput = nil
        latestFrames = [:]; previewConnections = []; configuredVideo = nil; split = false
        photoRequests = [:]
    }

    @MainActor
    func attachPreviews(back: AVCaptureVideoPreviewLayer, front: AVCaptureVideoPreviewLayer, id: UUID, revision: Int) {
        let transfer = CapturePreviewTransfer(back: back, front: front)
        queue.async { [weak self, transfer] in
            guard let self, self.expectedPreviewRevision == revision, self.previewID != id else { return }
            self.session.beginConfiguration()
            self.disconnectPreviewLayers()
            self.backPreview = transfer.back; self.frontPreview = transfer.front; self.previewID = id
            self.connectPreviews()
            self.session.commitConfiguration()
        }
    }

    @MainActor
    func detachPreviews(id: UUID) {
        queue.async { [self] in
            guard previewID == id else { return }
            session.beginConfiguration()
            disconnectPreviewLayers()
            session.commitConfiguration()
            backPreview = nil; frontPreview = nil; previewID = nil
        }
    }

    /// The layer's session setter owns removal of its preview connection and
    /// MultiCam observations. Removing that connection ourselves as well can
    /// remove the same KVO registration twice and abort the app on device.
    /// Call within a configuration transaction, retaining both layers until commit.
    private func disconnectPreviewLayers() {
        backPreview?.session = nil
        frontPreview?.session = nil
        previewConnections = []
    }

    private func connectPreviews() {
        guard previewConnections.isEmpty else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        for (position, port) in videoPorts {
            guard let layer = position == .back ? backPreview : frontPreview else { continue }
            layer.setSessionWithNoConnection(session)
            let connection = AVCaptureConnection(inputPort: port, videoPreviewLayer: layer)
            guard session.canAddConnection(connection) else { continue }
            session.addConnection(connection)
            Self.orient(connection)
            previewConnections.append(connection)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        do {
            if output === audioOutput { try writer?.appendAudio(sampleBuffer); return }
            guard let position = videoOutputs.first(where: { $0.value === output })?.key,
                  let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            latestFrames[position] = buffer
            guard let writer, position == activePosition else { return }
            let secondaryPosition: AVCaptureDevice.Position = position == .back ? .front : .back
            let secondary = split ? latestFrames[secondaryPosition] : nil
            if split, secondary == nil { return }
            try writer.appendVideo(buffer, secondary: secondary, at: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        } catch { failRecording(error, generation: writerGeneration) }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = photo.fileDataRepresentation()
        let identifier = photo.resolvedSettings.uniqueID
        queue.async { [weak self] in
            guard let self, let generation = self.photoRequests.removeValue(forKey: identifier), self.requests.matches(generation) else { return }
            DispatchQueue.main.async {
                guard self.requests.matches(generation) else { return }
                self.isCapturing = false
                if let error { self.error = error.localizedDescription }
                else if let data { self.capturedPhoto = data; self.resultID = UUID() }
                else { self.error = "The photo couldn't be captured. Please try again." }
            }
        }
    }


    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        let identifier = resolvedSettings.uniqueID
        let message = error?.localizedDescription ?? "The photo couldn't be processed. Please try again."
        queue.async { [weak self] in
            guard let self, let generation = self.photoRequests.removeValue(forKey: identifier), self.requests.matches(generation) else { return }
            // Normal processing consumes the request first. A remaining request means no image arrived.
            DispatchQueue.main.async {
                guard self.requests.matches(generation) else { return }
                self.isCapturing = false
                self.error = message
            }
        }
    }

}

enum CaptureFailure: LocalizedError {
    case unavailable, interrupted
    var errorDescription: String? {
        switch self {
        case .unavailable: "This capture device isn't available. Please try again or choose Library."
        case .interrupted: "Capture was interrupted. Your saved media is safe; try recording again."
        }
    }
}

struct CameraPreview: View {
    let camera: CaptureCamera
    var onFlip: () -> Void = {}
    private struct Identity: Hashable { let camera: ObjectIdentifier; let revision: Int }
    var body: some View {
        // A prepared camera replaces the sheet's initial State instance. A new
        // owner needs its own coordinator, layers and gesture callbacks too.
        CameraPreviewSurface(camera: camera, onFlip: onFlip)
            .id(Identity(camera: ObjectIdentifier(camera), revision: camera.previewRevision))
    }
}

struct CameraPreviewSurface: UIViewRepresentable {
    let camera: CaptureCamera
    var onFlip: () -> Void = {}
    func makeCoordinator() -> Coordinator { Coordinator(camera: camera) }
    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView(revision: camera.previewRevision)
        view.onFlip = onFlip
        view.zoomBegan = { camera.zoomFactor }
        view.zoomChanged = { camera.setZoomFactor($0) }
        context.coordinator.id = view.id
        camera.attachPreviews(back: view.back, front: view.front, id: view.id, revision: view.revision)
        return view
    }
    func updateUIView(_ view: PreviewView, context: Context) {
        view.onFlip = onFlip
        view.zoomBegan = { camera.zoomFactor }
        view.zoomChanged = { camera.setZoomFactor($0) }
        camera.attachPreviews(back: view.back, front: view.front, id: view.id, revision: view.revision)
        view.primary = camera.position
        view.split = camera.dualEnabled
        view.setNeedsLayout()
    }
    static func dismantleUIView(_ view: PreviewView, coordinator: Coordinator) {
        coordinator.camera.detachPreviews(id: view.id)
    }
    final class Coordinator {
        let camera: CaptureCamera
        var id: UUID?
        init(camera: CaptureCamera) { self.camera = camera }
    }
    final class PreviewView: UIView, UIGestureRecognizerDelegate {
        let id = UUID()
        let revision: Int
        let back = AVCaptureVideoPreviewLayer()
        let front = AVCaptureVideoPreviewLayer()
        var primary: AVCaptureDevice.Position = .back
        var split = false
        var zoomBegan: (() -> CGFloat)?
        var zoomChanged: ((CGFloat) -> Void)?
        var onFlip: (() -> Void)?
        private var pinchOrigin: CGFloat = 1
        private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        init(frame: CGRect = .zero, revision: Int) {
            self.revision = revision
            super.init(frame: frame)
            backgroundColor = .black
            clipsToBounds = true
            [back, front].forEach { $0.videoGravity = .resizeAspectFill; layer.addSublayer($0) }
            isMultipleTouchEnabled = true
            pinch.delegate = self
            pinch.cancelsTouchesInView = false
            addGestureRecognizer(pinch)
            let flip = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
            flip.numberOfTapsRequired = 2
            addGestureRecognizer(flip)
            accessibilityIdentifier = "camera-preview"
        }
        @objc private func doubleTapped() { onFlip?() }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            gestureRecognizer === pinch || otherGestureRecognizer === pinch
        }
        @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
            if recognizer.state == .began { pinchOrigin = zoomBegan?() ?? 1 }
            if recognizer.state == .began || recognizer.state == .changed {
                zoomChanged?(min(6, max(1, pinchOrigin * recognizer.scale)))
            }
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let primaryLayer = primary == .back ? back : front
            let secondaryLayer = primary == .back ? front : back
            primaryLayer.frame = split ? CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height / 2) : bounds
            secondaryLayer.frame = CGRect(x: 0, y: bounds.height / 2, width: bounds.width, height: bounds.height / 2)
            primaryLayer.isHidden = false
            secondaryLayer.isHidden = !split
            CATransaction.commit()
        }
    }
}
/// A clean player surface leaves review actions in the same places as capture.
struct CaptureMoviePreview: UIViewRepresentable {
    let player: AVPlayer?
    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }
    func updateUIView(_ uiView: PlayerView, context: Context) { uiView.playerLayer.player = player }
    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

@MainActor
@Observable
private final class CaptureMovieReview {
    var frames: [UIImage] = []
    var duration: Double = 0
    var currentTime: Double = 0
    var isPlaying = false
    var isScrubbing = false
    @ObservationIgnored private var observer: Any?
    @ObservationIgnored private var player: AVPlayer?

    func load(url: URL, player: AVPlayer) async {
        stopObserving()
        self.player = player
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.currentTime = max(0, time.seconds.isFinite ? time.seconds : 0)
                self.isPlaying = player.rate > 0
            }
        }
        let asset = AVURLAsset(url: url)
        guard let time = try? await asset.load(.duration), time.seconds.isFinite, time.seconds > 0 else { return }
        duration = time.seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 140, height: 180)
        let count = min(36, max(12, Int(ceil(duration * 2))))
        var result: [UIImage] = []
        for index in 0..<count {
            guard !Task.isCancelled else { generator.cancelAllCGImageGeneration(); return }
            let seconds = duration * Double(index) / Double(count)
            if let frame = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)) {
                result.append(UIImage(cgImage: frame.image))
            }
        }
        guard !Task.isCancelled else { return }
        frames = result
    }

    func seek(to seconds: Double) {
        let position = min(duration, max(0, seconds))
        player?.pause()
        isPlaying = false
        currentTime = position
        player?.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func togglePlayback() {
        guard let player else { return }
        if isPlaying { player.pause(); isPlaying = false }
        else {
            if currentTime >= duration - 0.1 { player.seek(to: .zero) }
            player.play()
            isPlaying = true
        }
    }

    func stopObserving() {
        if let observer { player?.removeTimeObserver(observer) }
        observer = nil
        player?.pause()
        player = nil
    }
}

/// Scroll the actual video frames beneath a fixed playhead to seek in the recording.
struct CaptureMovieTimeline: View {
    let url: URL
    let player: AVPlayer
    @State private var review = CaptureMovieReview()
    @State private var scrollPosition = ScrollPosition(x: 0)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ObservationIgnored private var timelineWidth: CGFloat { max(1, CGFloat(review.frames.count) * 46 - 2) }

    var body: some View {
        HStack(spacing: 10) {
            playbackButton
            timeline
        }
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
        .task(id: url) { await review.load(url: url, player: player) }
        .onDisappear { review.stopObserving() }
    }

    @ObservationIgnored private var playbackButton: some View {
        Button { review.togglePlayback() } label: {
            Image(systemName: review.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 54)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(review.isPlaying ? "Pause video" : "Play video")
        .accessibilityIdentifier("preview-video")
    }

    @ObservationIgnored private var timeline: some View {
        GeometryReader { geometry in
            timelineTrack(width: geometry.size.width)
        }
        .frame(height: 54)
        .overlay { playhead }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Video timeline")
        .accessibilityValue("\(Int(review.currentTime)) of \(Int(review.duration)) seconds")
        .accessibilityAdjustableAction { direction in adjustTimeline(direction) }
        .accessibilityIdentifier("video-timeline")
    }

    @ObservationIgnored private var playhead: some View {
        RoundedRectangle(cornerRadius: 2).fill(.white).frame(width: 3, height: 60)
            .shadow(color: .black.opacity(0.4), radius: 2).allowsHitTesting(false)
    }

    private func timelineTrack(width: CGFloat) -> some View {
        ScrollView(.horizontal) { frames.padding(.horizontal, width / 2) }
            .scrollIndicators(.hidden)
            .scrollPosition($scrollPosition)
            .onChange(of: review.currentTime) { _, time in followPlayback(time) }
            .onScrollGeometryChange(for: CGFloat.self) { scroll in
                max(0, scroll.contentOffset.x + scroll.contentInsets.leading)
            } action: { _, offset in seekTimeline(offset) }
            .onScrollPhaseChange { _, phase in updateScrollPhase(phase) }
    }

    @ObservationIgnored private var frames: some View {
        HStack(spacing: 2) {
            ForEach(review.frames.indices, id: \.self) { index in
                Image(uiImage: review.frames[index]).resizable().scaledToFill()
                    .frame(width: 44, height: 54).clipped()
            }
        }
    }

    private func followPlayback(_ time: Double) {
        guard !review.isScrubbing, review.duration > 0, !review.frames.isEmpty else { return }
        let position = CGFloat(time / review.duration) * timelineWidth
        if review.isPlaying, !reduceMotion {
            withAnimation(.linear(duration: 0.1)) { scrollPosition.scrollTo(x: position) }
        } else { scrollPosition.scrollTo(x: position) }
    }

    private func seekTimeline(_ offset: CGFloat) {
        guard review.isScrubbing, !review.frames.isEmpty else { return }
        review.seek(to: Double(offset / timelineWidth) * review.duration)
    }

    private func updateScrollPhase(_ phase: ScrollPhase) {
        review.isScrubbing = phase == .tracking || phase == .interacting || phase == .decelerating
        if phase == .tracking { review.seek(to: review.currentTime) }
    }

    private func adjustTimeline(_ direction: AccessibilityAdjustmentDirection) {
        review.seek(to: review.currentTime + (direction == .increment ? 1 : -1))
    }
}
