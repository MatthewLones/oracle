import AVKit
import PhotosUI
import SwiftUI

private enum CaptureMode: String, CaseIterable, Identifiable {
    case library = "Library", photo = "Photo", record = "Record", audio = "Audio", note = "Note"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .record: "record.circle"
        case .audio: "waveform"
        case .photo: "camera"
        case .library: "photo.on.rectangle"
        case .note: "textformat"
        }
    }
    var isCamera: Bool { self == .record || self == .photo }
}

struct AddMediaSheet: View {
    let date: Date
    var initialPurpose: PostPurpose = .dailyReflection
    var questionID: String? = nil
    var questionText: String? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @State private var mode: CaptureMode = .record
    @State private var camera = CaptureCamera()
    @State private var cameraTask: Task<Void, Never>?
    @State private var audio = CaptureAudio()
    @State private var audioTask: Task<Void, Never>?
    @State private var selection: [PhotosPickerItem] = []
    @State private var showingLibrary = false
    @State private var isImporting = false
    @State private var importedCount = 0
    @State private var importError: String?
    @State private var reviewImage: UIImage?
    @State private var reviewMovie: URL?
    @State private var reviewPlayer: AVPlayer?
    @State private var recordingStarted: Date?
    @State private var note = ""
    @State private var editingNote = false
    @State private var holdingAudio = false
    @State private var holdZoomOrigin: CGFloat = 1
    @State private var cameraHold = CaptureHoldSession()
    @State private var shutterTouchActive = false
    @State private var videoStartTask: Task<Void, Never>?
    @State private var viewActive = false
    @State private var dualUnavailable = false
    @State private var publicationDraft: PublicationDraft?
    @State private var stagedDraft: PublicationDraft?
    @State private var publicationCompleted = false
    @State private var showingDrafts = false
    #if DEBUG
    @State private var fixtureLoaded = false
    #endif

    private var recording: Bool { camera.isRecording || audio.isRecording }
    private var holdingCamera: Bool { cameraHold.holding }
    private var quickTakeLocked: Bool { cameraHold.locked }
    private var reviewing: Bool { reviewImage != nil || reviewMovie != nil }
    private var locked: Bool { recording || shutterTouchActive || holdingCamera || cameraHold.preparing || quickTakeLocked || camera.isCapturing || camera.isFinishing || isImporting }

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
            if !mode.isCamera { header.padding(.top, 12) }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(mode.isCamera ? Color.black : JournalStyle.background)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .overlay(alignment: .top) { if mode.isCamera { header.padding(.top, 12) } }
                .padding(.horizontal, mode.isCamera ? 6 : 12)
                .gesture(modeSwipe)
            if let error = importError ?? audio.error {
                Text(error).font(.footnote).foregroundStyle(.red)
                    .multilineTextAlignment(.center).padding(.horizontal, 20).padding(.top, 8)
            }
            if !editingNote { modeBar.gesture(modeSwipe) }
        }
        .safeAreaPadding(.top, 12)
        .background(JournalStyle.background)
        .foregroundStyle(.primary)
        .presentationBackground(JournalStyle.background)
        .interactiveDismissDisabled(locked)
        .onAppear {
            viewActive = true
            store.isCapturingMedia = true
            note = NoteDraftStore().text(ownerID: store.me.id, date: date)
            activateMode()
        }
        .task {
            #if DEBUG
            if !fixtureLoaded, CapturePreviewFixtures.requestedKind != nil { await loadPreviewFixture() }
            #endif
        }
        .onChange(of: mode) { _, newMode in
            cacheNote()
            editingNote = false
            audioTask?.cancel()
            audio.cancelPendingRecording()
            audio.pause()
            importError = nil
            activateMode()
            if newMode == .library { showingLibrary = true }
        }
        .onChange(of: note) { _, _ in cacheNote() }
        .onChange(of: camera.resultID) { _, _ in acceptCameraResult() }
        .onChange(of: camera.isRecording) { _, active in
            if !active { cameraHold.unlock() }
        }
        .photosPicker(isPresented: $showingLibrary, selection: $selection, maxSelectionCount: 20,
                      matching: .any(of: [.images, .videos]))
        .onChange(of: selection) { _, items in
            guard !items.isEmpty, !isImporting else { return }
            Task { await importItems(items) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                cacheNote()
                cancelCameraHold()
                cameraTask?.cancel()
                audioTask?.cancel()
                audio.stopRecording()
                audio.pause()
                camera.stop()
            } else if phase == .active { activateMode() }
        }
        .onDisappear {
            viewActive = false
            store.isCapturingMedia = false
            cacheNote()
            cancelCameraHold()
            cameraTask?.cancel()
            camera.stop()
            audioTask?.cancel()
            audio.discard()
            clearReview()
        }
        .sheet(item: $publicationDraft, onDismiss: {
            if publicationCompleted { dismiss() }
        }) { draft in
            PostComposerSheet(draft: draft) {
                publicationCompleted = true
                note = ""
                NoteDraftStore().clear(ownerID: store.me.id, date: date)
                publicationDraft = nil
            }.journalSheet()
        }
        .sheet(isPresented: $showingDrafts) { PublicationDraftsSheet().journalSheet() }
        .alert("Front and back recording", isPresented: $dualUnavailable) {
            Button("OK", role: .cancel) {}
        } message: { Text("This iPhone can't record both cameras at once. You can still switch cameras while recording.") }
    }

    private var header: some View {
        HStack {
            Button { if reviewing { retake() } else { close() } } label: {
                Image(systemName: "xmark").font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44).background(mode.isCamera ? .black.opacity(0.22) : .clear, in: Circle())
            }.buttonStyle(.plain).disabled(locked)
                .accessibilityLabel(reviewing ? "Retake capture" : "Close capture").accessibilityIdentifier("close-capture")
            Spacer()
            if !recording && !reviewing && !editingNote && !store.state.tribe.drafts.isEmpty {
                Button { showingDrafts = true } label: {
                    Image(systemName: "tray.full").font(.system(size: 21)).frame(width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("Saved drafts").accessibilityIdentifier("capture-drafts")
            }
            if mode == .record, !reviewing {
                Button {
                    if camera.supportsDual { camera.setDualEnabled(!camera.dualEnabled) }
                    else { dualUnavailable = true }
                } label: {
                    Image(systemName: "rectangle.split.1x2").font(.system(size: 22))
                        .frame(width: 44, height: 44).background(camera.dualEnabled ? .white.opacity(0.22) : .black.opacity(0.22), in: Circle())
                }.buttonStyle(.plain).disabled(!camera.ready || camera.isFinishing)
                    .accessibilityLabel("Front and back recording")
                    .accessibilityValue(camera.dualEnabled ? "On" : "Off").accessibilityIdentifier("camera-dual-mode")
            } else if mode == .note {
                if editingNote {
                    Button { editingNote = false } label: {
                        Image(systemName: "keyboard.chevron.compact.down").font(.system(size: 20)).frame(width: 44, height: 44)
                    }.buttonStyle(.plain).accessibilityLabel("Hide keyboard").accessibilityIdentifier("hide-note-keyboard")
                }
                Button("Done") { publishNote() }.font(.system(size: 16, weight: .semibold))
                    .disabled(locked).frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("save-note")
            }
        }.foregroundStyle(mode.isCamera ? Color.white : Color.primary)
            .padding(.horizontal, 12).padding(.bottom, 8)
    }

    @ViewBuilder private var content: some View {
        switch mode {
        case .record, .photo: cameraContent
        case .audio: audioContent
        case .library: libraryContent
        case .note: noteContent
        }
    }

    private var cameraContent: some View {
        GeometryReader { geometry in
            ZStack {
                cameraSurface(size: geometry.size)
                VStack {
                    if camera.isRecording {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            HStack(spacing: 6) {
                                if quickTakeLocked { Image(systemName: "lock.fill").font(.system(size: 12, weight: .semibold)) }
                                Text(elapsed(context.date.timeIntervalSince(recordingStarted ?? context.date)))
                            }
                                .accessibilityIdentifier("camera-recording-state")
                                .accessibilityLabel(quickTakeLocked ? "Recording locked" : "Recording")
                                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                .foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8)
                                .background(.red, in: Capsule())
                        }.padding(.top, 66)
                    }
                    Spacer(minLength: 0)
                    if reviewing { cameraReviewControls }
                    else { cameraControls }
                }
            }
        }
    }

    @ViewBuilder private func cameraSurface(size: CGSize) -> some View {
        if let reviewImage {
            Image(uiImage: reviewImage).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped()
        } else if reviewMovie != nil { CaptureMoviePreview(player: reviewPlayer) }
        else {
            CameraPreview(camera: camera).contentShape(Rectangle())
                .onTapGesture(count: 2) { flipCamera() }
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
            } else if !camera.ready || camera.isFinishing { ProgressView().tint(.white) }
        }
    }

    private var cameraReviewControls: some View {
        HStack(spacing: 14) {
            if let reviewMovie, let reviewPlayer { CaptureMovieTimeline(url: reviewMovie, player: reviewPlayer) }
            else { Spacer(minLength: 0) }
            captureAction(symbol: "checkmark", label: "Add to day", identifier: "save-camera-capture", darkViewport: true) { saveCameraCapture() }
        }.foregroundStyle(.white).padding(.horizontal, 18).padding(.bottom, 22)
    }

    private var cameraControls: some View {
        HStack {
            Color.clear.frame(width: 52, height: 52)
            Spacer(minLength: 0)
            CaptureShutter(style: mode == .photo ? .photo : .video, recording: camera.isRecording,
                           enabled: camera.ready && !camera.isCapturing && !camera.isFinishing,
                           identifier: "camera-shutter", label: camera.isRecording ? "Stop video" : mode == .photo ? "Take photo" : "Record video",
                           tap: cameraShutterTap, holdBegan: beginCameraHold, holdEnded: endCameraHold,
                           holdMoved: { distance in
                               camera.setZoomFactor(CaptureCamera.zoomForDrag(distance, origin: holdZoomOrigin))
                           }, holdDragged: updateCameraHold, touchChanged: { shutterTouchActive = $0 },
                           holdCancelled: cancelCameraHold, interactionActive: viewActive && scenePhase == .active)
                .frame(width: 112, height: 112)
            Spacer(minLength: 0)
            if mode == .photo && holdingCamera {
                Image(systemName: quickTakeLocked ? "lock.fill" : "lock.open")
                    .font(.system(size: 23)).foregroundStyle(.white)
                    .frame(width: 52, height: 52).background(.black.opacity(0.35), in: Circle())
                    .accessibilityLabel(quickTakeLocked ? "Recording locked" : "Slide right to lock recording")
                    .accessibilityIdentifier("camera-quicktake-lock")
                    .allowsHitTesting(false)
            } else {
                Button { flipCamera() } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 23))
                        .frame(width: 52, height: 52).background(.black.opacity(0.35), in: Circle())
                }.buttonStyle(.plain).foregroundStyle(.white).disabled(!camera.ready || camera.isCapturing || camera.isFinishing)
                    .accessibilityLabel("Switch camera").accessibilityIdentifier("camera-flip")
            }
        }.padding(.horizontal, 22).padding(.bottom, 22)
            .background(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.32)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            }
    }

    private var audioContent: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 12)
            AudioWaveform(samples: audio.samples, progress: audio.duration > 0 ? audio.playbackTime / audio.duration : 0)
                .frame(height: 110).padding(.horizontal, 24).accessibilityIdentifier("audio-waveform")
            Text(elapsed(audio.isPlaying ? audio.playbackTime : audio.duration))
                .font(.system(.title, design: .monospaced).weight(.medium)).accessibilityIdentifier("audio-elapsed")
            Spacer(minLength: 12)
            audioControls
        }
    }

    private var audioControls: some View {
        HStack {
            if audio.recordingURL != nil, !audio.isRecording {
                Button { audio.discard() } label: { Image(systemName: "trash").font(.system(size: 22)).frame(width: 52, height: 52) }
                    .buttonStyle(.plain).accessibilityLabel("Discard recording").accessibilityIdentifier("discard-audio")
                Spacer(minLength: 0)
                Button { audio.togglePlayback() } label: {
                    Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 26))
                        .frame(width: 78, height: 78).background(JournalStyle.surface, in: Circle()).frame(width: 112, height: 112)
                }.buttonStyle(.plain).accessibilityLabel(audio.isPlaying ? "Pause recording" : "Preview recording").accessibilityIdentifier("preview-audio")
                Spacer(minLength: 0)
                captureAction(symbol: "checkmark", label: "Add to day", identifier: "save-audio") { saveAudio() }
                    .frame(width: 52, height: 52)
            } else {
                Color.clear.frame(width: 52, height: 52)
                Spacer(minLength: 0)
                CaptureShutter(style: .audio, recording: audio.isRecording, enabled: !audio.isRequestingPermission || holdingAudio,
                               identifier: "audio-record", label: audio.isRecording ? "Stop audio recording" : "Record audio",
                               tap: audioShutterTap, holdBegan: beginAudioHold, holdEnded: endAudioHold,
                               interactionActive: viewActive && scenePhase == .active)
                    .frame(width: 112, height: 112)
                Spacer(minLength: 0)
                Color.clear.frame(width: 52, height: 52)
            }
        }.padding(.horizontal, 22).padding(.bottom, 22)
    }

    private var libraryContent: some View {
        VStack(spacing: 22) {
            Spacer()
            if isImporting {
                ProgressView()
                Text("Adding \(importedCount) of \(selection.count)…").font(.callout).foregroundStyle(.secondary)
            } else {
                Button { showingLibrary = true } label: {
                    Label("Choose photos and videos", systemImage: "photo.on.rectangle")
                        .font(.body.weight(.medium)).padding(.horizontal, 24).padding(.vertical, 16)
                        .background(JournalStyle.surface, in: Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("capture-library")
            }
            Spacer()
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noteContent: some View {
        NoteTextEditor(text: $note, bodyFontSize: 20, isEditing: $editingNote)
            .padding(.horizontal, 12).padding(.top, 8)
            .overlay(alignment: .topLeading) {
                if note.isEmpty { Text("Title").font(.system(size: 30, weight: .bold)).foregroundStyle(.tertiary)
                    .padding(.leading, 20).padding(.top, 20).allowsHitTesting(false) }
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
                }.buttonStyle(.plain).disabled(locked || reviewing)
                    .accessibilityIdentifier("capture-mode.\(item.rawValue.lowercased())").accessibilityAddTraits(mode == item ? .isSelected : [])
            }
        }.padding(.horizontal, 10).padding(.bottom, 4)
    }

    private var modeSwipe: some UIGestureRecognizerRepresentable {
        HorizontalPanGesture(enabled: !locked && !reviewing && !showingLibrary) { translation, velocity, cancelled in
            guard !cancelled, !locked, !reviewing, !showingLibrary,
                  abs(translation.width) > 65,
                  let index = CaptureMode.allCases.firstIndex(of: mode) else { return }
            let next = index + (translation.width < 0 ? 1 : -1)
            if CaptureMode.allCases.indices.contains(next) { mode = CaptureMode.allCases[next] }
        }
    }

    private func activateMode() {
        cameraTask?.cancel()
        camera.stop()
        guard viewActive, mode.isCamera, !reviewing else { return }
        #if DEBUG
        if !fixtureLoaded, CapturePreviewFixtures.requestedKind != nil { return }
        #endif
        cameraTask = Task { await camera.start(video: mode == .record) }
    }
    private func flipCamera() {
        guard camera.ready, !camera.isCapturing, !camera.isFinishing, !reviewing else { return }
        Task { await camera.flip(video: mode == .record) }
    }
    private func cameraShutterTap() {
        if cameraHold.preparing { cancelCameraHold() }
        else if camera.isRecording { cameraHold.cancel(); camera.stopRecording() }
        else if mode == .photo { camera.takePhoto() }
        else { startVideo() }
    }
    private func startVideo() { recordingStarted = .now; camera.startRecording() }
    private func beginCameraHold() {
        videoStartTask?.cancel()
        let token = cameraHold.begin(preparing: mode == .photo)
        holdZoomOrigin = camera.zoomFactor
        recordingStarted = .now
        if mode == .photo {
            videoStartTask = Task {
                await camera.startQuickTakeRecording()
                // A cancelled permission/queue continuation belongs to its old
                // hold, and must never stop a more recent recording.
                guard cameraHold.finishPreparing(token: token) else { return }
                if camera.isRecording { recordingStarted = .now }
                else { cameraHold.unlock() }
                if Task.isCancelled || (!holdingCamera && !quickTakeLocked) { camera.stopRecording() }
            }
        } else { camera.startRecording() }
    }
    private func updateCameraHold(_ distance: CGSize) {
        guard mode == .photo, holdingCamera, !quickTakeLocked, camera.error == nil,
              distance.width >= 70, abs(distance.height) < 90 else { return }
        cameraHold.lock()
        if store.state.hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }
    private func endCameraHold() {
        if cameraHold.release() { videoStartTask?.cancel(); camera.stopRecording() }
    }
    private func cancelCameraHold() {
        cameraHold.cancel()
        shutterTouchActive = false
        videoStartTask?.cancel()
        camera.stopRecording()
    }
    private func audioShutterTap() {
        if audio.isRecording { audio.stopRecording() }
        else { audioTask = Task { await audio.record() } }
    }
    private func beginAudioHold() {
        holdingAudio = true
        audioTask = Task {
            await audio.record()
            if !holdingAudio, audio.isRecording { audio.stopRecording() }
        }
    }
    private func endAudioHold() {
        holdingAudio = false
        audioTask?.cancel()
        audio.stopRecording()
    }
    private func acceptCameraResult() {
        if let data = camera.capturedPhoto { reviewImage = UIImage(data: data); camera.capturedPhoto = nil }
        if let url = camera.capturedMovie { reviewMovie = url; reviewPlayer = AVPlayer(url: url); camera.capturedMovie = nil }
        camera.stop()
    }
    private func retake() { stagedDraft = nil; clearReview(); activateMode() }
    private func cacheNote() { NoteDraftStore().save(note, ownerID: store.me.id, date: date) }
    private func close() { editingNote = false; cacheNote(); dismiss() }
    private func publishNote() {
        guard !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { close(); return }
        do {
            let filename = try MediaLibrary.shared.storeNote(text: note, appearance: colorScheme)
            editingNote = false
            stage([PublicationMedia(filename: filename, kind: .photo, date: date)], purpose: .note)
        } catch { importError = error.localizedDescription }
    }
    private func captureAction(symbol: String, label: String, identifier: String, darkViewport: Bool = false,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 23, weight: .semibold))
                .foregroundStyle(darkViewport ? Color.black : JournalStyle.background)
                .frame(width: 52, height: 52).background(darkViewport ? Color.white : Color.primary, in: Circle())
        }.buttonStyle(.plain).accessibilityLabel(label).accessibilityIdentifier(identifier)
    }
    private func saveCameraCapture() {
        if let stagedDraft { publicationDraft = stagedDraft; return }
        do {
            let media: PublicationMedia
            if let reviewImage, let data = reviewImage.jpegData(compressionQuality: 0.95) {
                media = PublicationMedia(filename: try MediaLibrary.shared.storeImage(data), kind: .photo, date: date)
            } else if let reviewMovie {
                media = PublicationMedia(filename: try MediaLibrary.shared.storeVideo(reviewMovie), kind: .video, date: date)
            } else { throw MediaImportError.unavailable }
            stage([media], purpose: initialPurpose)
        } catch { importError = error.localizedDescription }
    }

    private func saveAudio() {
        if let stagedDraft { publicationDraft = stagedDraft; return }
        guard let url = audio.recordingURL else { return }
        audio.pause()
        do { stage([PublicationMedia(filename: try MediaLibrary.shared.storeAudio(url), kind: .audio, date: date)], purpose: initialPurpose) }
        catch { importError = error.localizedDescription }
    }

    private func stage(_ items: [PublicationMedia], purpose: PostPurpose) {
        let draft = PublicationDraft(items: items, purpose: purpose, questionID: questionID, questionText: questionText)
        guard store.saveDraft(draft) else { importError = store.errorMessage; return }
        reviewPlayer?.pause()
        audio.pause()
        stagedDraft = draft
        publicationDraft = draft
    }

    private func clearReview() {
        reviewPlayer?.pause()
        reviewPlayer = nil
        reviewImage = nil
        if let reviewMovie { try? FileManager.default.removeItem(at: reviewMovie) }
        reviewMovie = nil
    }

    private func importItems(_ items: [PhotosPickerItem]) async {
        isImporting = true
        importedCount = 0
        importError = nil
        defer { isImporting = false }
        var imported: [PublicationMedia] = []
        for item in items {
            do {
                let filename: String
                let kind: MediaKind
                if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                    guard let movie = try await item.loadTransferable(type: ImportedMovie.self) else { throw MediaImportError.unavailable }
                    defer { try? FileManager.default.removeItem(at: movie.url) }
                    filename = try MediaLibrary.shared.storeVideo(movie.url)
                    kind = .video
                } else {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw MediaImportError.unavailable }
                    filename = try MediaLibrary.shared.storeImage(data)
                    kind = .photo
                }
                imported.append(PublicationMedia(filename: filename, kind: kind, date: date))
                importedCount += 1
            } catch { importError = error.localizedDescription }
        }
        selection = []
        if !imported.isEmpty { stage(imported, purpose: initialPurpose) }
    }

    #if DEBUG
    private func loadPreviewFixture() async {
        guard let kind = CapturePreviewFixtures.requestedKind, !fixtureLoaded else { return }
        fixtureLoaded = true
        camera.stop()
        do {
            switch kind {
            case .photo:
                reviewImage = CapturePreviewFixtures.photo()
                mode = .photo
            case .video:
                let url = try await CapturePreviewFixtures.video()
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: url)
                    return
                }
                reviewMovie = url
                reviewPlayer = AVPlayer(url: url)
            case .audio:
                let url = try CapturePreviewFixtures.audio()
                audio.recordingURL = url
                audio.duration = try AVAudioPlayer(contentsOf: url).duration
                audio.loadWaveform(url)
                mode = .audio
            }
        } catch { importError = error.localizedDescription }
    }
    #endif

    private func elapsed(_ time: TimeInterval) -> String {
        let seconds = max(0, Int(time))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}
