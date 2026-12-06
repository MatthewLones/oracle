import AVKit
import SwiftUI

private enum CaptureMode: String, CaseIterable, Identifiable {
    case record = "Record", audio = "Audio"
    var id: String { rawValue }
    var symbol: String { self == .record ? "record.circle" : "waveform" }
}

struct AddMediaSheet: View {
    let date: Date
    var initialKind: MediaKind = .video
    var videoOnly = true
    var initialPurpose: PostPurpose = .dailyReflection
    var questionID: String? = nil
    var questionText: String? = nil
    var onSaved: () -> Void = {}
    var preparedCamera: CaptureCamera? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var mode: CaptureMode = .record
    @State private var camera = CaptureCamera()
    @State private var cameraTask: Task<Void, Never>?
    @State private var audio = CaptureAudio()
    @State private var audioTask: Task<Void, Never>?
    @State private var cameraHold = CaptureHoldSession()
    @State private var shutterTouchActive = false
    @State private var holdingAudio = false
    @State private var holdZoomOrigin: CGFloat = 1
    @State private var recordingStarted: Date?
    @State private var viewActive = false
    @State private var dualUnavailable = false
    @State private var saving = false
    @State private var saved = false
    @State private var saveError: String?
    @State private var pendingURL: URL?
    @State private var pendingKind: MediaKind = .video
    @State private var pendingMedia: PublicationMedia?
    @State private var recordingID = UUID().uuidString
    #if DEBUG
    @State private var fixtureLoaded = false
    #endif

    private var locked: Bool {
        camera.isRecording || audio.isRecording || shutterTouchActive || cameraHold.holding
            || camera.isFinishing || saving || audio.isRequestingPermission
    }

    var body: some View {
        #if DEBUG
        if CaptureTouchHarness.requested { CaptureTouchHarness() }
        else { captureBody }
        #else
        captureBody
        #endif
    }

    private var captureBody: some View {
        VStack(spacing: 0) {
            if let questionText, !questionText.isEmpty {
                Text(questionText).font(JournalStyle.heading(23)).tracking(-0.4).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 24).padding(.top, 3).padding(.bottom, 16)
                    .accessibilityIdentifier("capture.queued-question")
            }
            if mode == .audio { header.padding(.top, 12) }
            Group {
                if mode == .record { cameraContent }
                else { audioContent }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(mode == .record ? Color.black : JournalStyle.background)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .overlay(alignment: .top) { if mode == .record { header.padding(.top, 12) } }
                .padding(.horizontal, mode == .record ? 6 : 12)
                .gesture(modeSwipe)
            if let error = saveError ?? audio.error {
                Text(error).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                    .padding(.horizontal, 20).padding(.top, 8)
                if pendingURL != nil {
                    Button("Retry saving") { savePendingCapture() }.accessibilityIdentifier("capture.retry-save")
                }
            }
            if !videoOnly { modeBar.gesture(modeSwipe) }
        }.safeAreaPadding(.top, 12).background(JournalStyle.background).foregroundStyle(.primary)
            .presentationBackground(JournalStyle.background).interactiveDismissDisabled(locked)
            .onAppear { if let preparedCamera { camera = preparedCamera }; mode = initialKind == .audio ? .audio : .record; viewActive = true; store.isCapturingMedia = true; activateMode() }
            .task {
                #if DEBUG
                if !fixtureLoaded, CapturePreviewFixtures.requestedKind != nil { await loadCaptureFixture() }
                #endif
            }
            .onChange(of: mode) { _, _ in
                audioTask?.cancel(); audio.cancelPendingRecording(); audio.pause()
                saveError = nil; activateMode()
            }
            .onChange(of: camera.resultID) { _, _ in
                guard viewActive, let url = camera.capturedMovie else { return }
                camera.capturedMovie = nil; cameraHold.cancel(); camera.stop()
                pendingURL = url; pendingKind = .video; savePendingCapture()
            }
            .onChange(of: audio.isRecording) { wasRecording, recording in
                guard wasRecording, !recording, viewActive, audio.error == nil,
                      let url = audio.recordingURL else { return }
                pendingURL = url; pendingKind = .audio; savePendingCapture()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    cameraHold.cancel(); cameraTask?.cancel(); camera.stop()
                    audioTask?.cancel(); audio.stopRecording(); audio.pause()
                } else if phase == .active { activateMode() }
            }
            .onDisappear {
                viewActive = false; store.isCapturingMedia = false
                cameraHold.cancel(); cameraTask?.cancel(); camera.stop()
                audioTask?.cancel(); audio.discard()
                if saved, pendingKind == .video, let pendingURL { try? FileManager.default.removeItem(at: pendingURL) }
            }
            .alert("Front and back recording", isPresented: $dualUnavailable) {
                Button("OK", role: .cancel) {}
            } message: { Text("This iPhone can't record both cameras at once. You can still switch cameras while recording.") }
    }

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                    .background(mode == .record ? .black.opacity(0.22) : .clear, in: Circle())
            }.buttonStyle(.plain).disabled(locked).accessibilityLabel("Close capture").accessibilityIdentifier("close-capture")
            Spacer()
            if mode == .record {
                Button {
                    if camera.supportsDual { camera.setDualEnabled(!camera.dualEnabled) }
                    else { dualUnavailable = true }
                } label: {
                    Image(systemName: "rectangle.split.1x2").font(.system(size: 22)).frame(width: 44, height: 44)
                        .background(camera.dualEnabled ? .white.opacity(0.22) : .black.opacity(0.22), in: Circle())
                }.buttonStyle(.plain).disabled(!camera.ready || camera.isFinishing || pendingURL != nil)
                    .accessibilityLabel("Front and back recording").accessibilityValue(camera.dualEnabled ? "On" : "Off")
                    .accessibilityIdentifier("camera-dual-mode")
            }
        }.foregroundStyle(mode == .record ? Color.white : Color.primary).padding(.horizontal, 12).padding(.bottom, 8)
    }

    private var cameraContent: some View {
        GeometryReader { geometry in
            ZStack {
                CameraPreview(camera: camera, onFlip: flipCamera).contentShape(Rectangle())
                    .accessibilityAction(named: "Switch camera") { flipCamera() }
                if let error = camera.error {
                    VStack(spacing: 18) {
                        Image(systemName: "camera").font(.system(size: 42, weight: .ultraLight))
                        Text(error).font(.callout).multilineTextAlignment(.center)
                        if AVCaptureDevice.authorizationStatus(for: .video) == .denied || AVCaptureDevice.authorizationStatus(for: .audio) == .denied {
                            Button("Open Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                            }.buttonStyle(.bordered)
                        }
                    }.foregroundStyle(.white.opacity(0.75)).padding(32)
                } else if !camera.ready || camera.isFinishing || saving { ProgressView().tint(.white) }
                VStack {
                    if camera.isRecording {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(RecordingDuration.label(context.date.timeIntervalSince(recordingStarted ?? context.date)))
                                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                .foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8)
                                .background(.red, in: Capsule()).accessibilityIdentifier("camera-recording-state")
                        }.padding(.top, 66).allowsHitTesting(false)
                    }
                    Spacer(minLength: 0)
                }.allowsHitTesting(false)
            }.frame(width: geometry.size.width, height: geometry.size.height)
                .overlay(alignment: .bottom) { cameraControls }
        }
    }

    private var cameraControls: some View {
        HStack {
            Color.clear.frame(width: 52, height: 52)
            Spacer(minLength: 0)
            CaptureShutter(style: .video, recording: camera.isRecording,
                enabled: camera.ready && !camera.isCapturing && !camera.isFinishing && pendingURL == nil,
                identifier: "camera-shutter", label: camera.isRecording ? "Stop video" : "Record video",
                tap: { if camera.isRecording { cameraHold.cancel(); camera.stopRecording() } else { startVideo() } },
                holdBegan: {
                    _ = cameraHold.begin(preparing: false)
                    holdZoomOrigin = camera.zoomFactor
                    if camera.isRecording { cameraHold.lock() } else { startVideo() }
                },
                holdEnded: { if cameraHold.release() { camera.stopRecording() } },
                holdMoved: { camera.setZoomFactor(CaptureCamera.zoomForDrag($0, origin: holdZoomOrigin)) },
                touchChanged: { shutterTouchActive = $0 },
                holdCancelled: {
                    let latched = cameraHold.locked
                    cameraHold.cancel(); shutterTouchActive = false
                    if !latched { camera.stopRecording() }
                },
                interactionActive: viewActive && scenePhase == .active, allowsRecordingHold: true)
                .frame(width: 112, height: 112)
            Spacer(minLength: 0)
            Button { flipCamera() } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 23)).frame(width: 52, height: 52)
                    .background(.black.opacity(0.35), in: Circle())
            }.buttonStyle(.plain).foregroundStyle(.white).disabled(!camera.ready || camera.isCapturing || camera.isFinishing || pendingURL != nil)
                .accessibilityLabel("Switch camera").accessibilityIdentifier("camera-flip")
        }.padding(.horizontal, 22).padding(.bottom, 22)
            .background(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.32)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            }
    }

    private var audioContent: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 12)
            AudioWaveform(samples: audio.samples).frame(height: 110).padding(.horizontal, 24).accessibilityIdentifier("audio-waveform")
            Text(RecordingDuration.label(audio.duration)).font(.system(.title, design: .monospaced).weight(.medium))
                .accessibilityIdentifier("audio-elapsed")
            Spacer(minLength: 12)
            CaptureShutter(style: .audio, recording: audio.isRecording,
                enabled: pendingURL == nil && (!audio.isRequestingPermission || holdingAudio),
                identifier: "audio-record", label: audio.isRecording ? "Stop audio recording" : "Record audio",
                tap: {
                    if audio.isRecording { audio.stopRecording() }
                    else { audioTask = Task { await audio.record() } }
                },
                holdBegan: {
                    holdingAudio = true
                    audioTask = Task { await audio.record(); if !holdingAudio, audio.isRecording { audio.stopRecording() } }
                },
                holdEnded: { holdingAudio = false; audioTask?.cancel(); audio.stopRecording() },
                interactionActive: viewActive && scenePhase == .active, allowsRecordingHold: true)
                .frame(width: 112, height: 112).padding(.bottom, 22)
        }
    }

    private var modeBar: some View {
        HStack(spacing: 0) {
            ForEach(CaptureMode.allCases) { item in
                Button { mode = item } label: {
                    VStack(spacing: 7) {
                        Image(systemName: item.symbol).font(.system(size: 23)).frame(width: 48, height: 40)
                            .background(mode == item ? JournalStyle.surface : .clear, in: Capsule())
                        Text(item.rawValue).font(.system(size: 11, weight: .medium))
                    }.frame(maxWidth: .infinity).padding(.vertical, 12).contentShape(Rectangle())
                        .foregroundStyle(mode == item ? Color.primary : Color.secondary)
                }.buttonStyle(.plain).disabled(locked || pendingURL != nil)
                    .accessibilityIdentifier("capture-mode.\(item.rawValue.lowercased())").accessibilityAddTraits(mode == item ? .isSelected : [])
            }
        }.padding(.horizontal, 10).padding(.bottom, 4)
    }
    private var modeSwipe: some UIGestureRecognizerRepresentable {
        HorizontalPanGesture(enabled: !videoOnly && !locked && pendingURL == nil) { translation, _, cancelled in
            guard !cancelled, !locked, pendingURL == nil, abs(translation.width) > 65 else { return }
            if translation.width < 0 { mode = .audio } else { mode = .record }
        }
    }
    private func activateMode() {
        cameraTask?.cancel()
        guard viewActive, mode == .record, pendingURL == nil else { camera.stop(); return }
        #if DEBUG
        if CapturePreviewFixtures.requestedKind != nil { return }
        #endif
        cameraTask = Task { await camera.start(video: true) }
    }
    private func flipCamera() {
        guard camera.ready, !camera.isCapturing, !camera.isFinishing, pendingURL == nil else { return }
        Task { await camera.flip(video: true) }
    }
    private func startVideo() { recordingStarted = .now; camera.startRecording() }
    private func savePendingCapture() {
        guard !saving, !saved, let pendingURL else { return }
        saving = true; saveError = nil
        defer { saving = false }
        do {
            if pendingMedia == nil {
                let filename = try pendingKind == .video ? MediaLibrary.shared.storeVideo(pendingURL) : MediaLibrary.shared.storeAudio(pendingURL)
                pendingMedia = PublicationMedia(filename: filename, kind: pendingKind, date: date)
            }
            guard let pendingMedia, store.saveRecording(pendingMedia, id: recordingID, purpose: initialPurpose,
                questionID: questionID, questionText: questionText) else {
                saveError = store.errorMessage ?? "This recording couldn't be saved. Try again."
                return
            }
            saved = true; onSaved(); dismiss()
        } catch { saveError = error.localizedDescription }
    }
    #if DEBUG
    private func loadCaptureFixture() async {
        guard let kind = CapturePreviewFixtures.requestedKind, !fixtureLoaded else { return }
        fixtureLoaded = true
        do {
            switch kind {
            case .photo: return
            case .video: pendingURL = try await CapturePreviewFixtures.video(); pendingKind = .video
            case .audio: pendingURL = try CapturePreviewFixtures.audio(); pendingKind = .audio
            }
            guard !Task.isCancelled, viewActive else { return }
            savePendingCapture()
        } catch { saveError = error.localizedDescription }
    }
    #endif
}
