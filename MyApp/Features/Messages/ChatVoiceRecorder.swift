import AVFoundation
import Observation
import Speech
import SwiftUI
import UIKit

struct ChatVoiceClip {
    let url: URL
    let duration: Double
    let waveform: [Double]
}

/// Chat owns only its temporary recording. The receiver copies the clip into
/// message storage synchronously before this recorder discards that temporary.
@MainActor @Observable
final class ChatVoiceRecorder {
    let audio = CaptureAudio()
    private(set) var holding = false
    private(set) var locked = false
    private(set) var cancelling = false
    @ObservationIgnored private var request = UUID()
    @ObservationIgnored private var task: Task<Void, Never>?
    var isBusy: Bool { holding || locked || audio.isRecording || audio.isRequestingPermission }

    func begin(locked: Bool) {
        ChatVoicePlaybackCoordinator.pauseAll()
        cancel()
        let token = UUID(); request = token
        self.locked = locked; holding = !locked; cancelling = false
        task = Task {
            await audio.record()
            guard request == token else { return }
            if !holding && !self.locked { audio.stopRecording() }
            if !audio.isRecording { self.locked = false; holding = false }
        }
    }
    func move(horizontal: CGFloat) { if holding { cancelling = horizontal < -75 } }
    func finish(send: (ChatVoiceClip) -> Void) {
        guard isBusy else { return }
        let shouldSend = !cancelling && audio.isRecording
        request = UUID(); task?.cancel(); task = nil
        holding = false; locked = false; cancelling = false
        audio.stopRecording()
        if shouldSend, audio.duration >= 0.25, let url = audio.recordingURL {
            send(ChatVoiceClip(url: url, duration: audio.duration, waveform: audio.samples))
        }
        audio.discard()
    }
    func cancel() {
        request = UUID(); task?.cancel(); task = nil
        holding = false; locked = false; cancelling = false
        audio.discard()
    }
}

/// A touch acquired by the microphone stays owned when dragged left outside it.
struct ChatMicrophoneControl: UIViewRepresentable {
    var recording: Bool
    var enabled = true
    var tap: () -> Void
    var began: () -> Void
    var moved: (CGFloat) -> Void
    var ended: () -> Void
    var cancelled: () -> Void
    func makeUIView(context: Context) -> Control { Control() }
    func updateUIView(_ view: Control, context: Context) {
        view.available = enabled; view.busy = recording; view.tap = tap; view.began = began
        view.moved = moved; view.ended = ended; view.cancelled = cancelled
        view.icon.image = UIImage(systemName: recording ? "arrow.up.circle.fill" : "mic")
        view.icon.tintColor = recording ? .systemRed : .label
        view.accessibilityLabel = recording ? "Send voice message" : "Record voice message"
        view.accessibilityHint = recording ? "Tap to send" : "Hold to record, release to send, slide left to cancel. Tap for hands-free recording."
    }
    static func dismantleUIView(_ view: Control, coordinator: ()) { view.finish(cancel: true) }
    final class Control: UIControl {
        let icon = UIImageView()
        var available = true
        var busy = false
        var tap: () -> Void = {}
        var began: () -> Void = {}
        var moved: (CGFloat) -> Void = { _ in }
        var ended: () -> Void = {}
        var cancelled: () -> Void = {}
        private var pending: DispatchWorkItem?
        private var holding = false
        private var active = false
        private var origin = CGPoint.zero
        private lazy var recognizer = Touch(target: self, action: #selector(touched(_:)))
        override init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true; accessibilityTraits = .button
            accessibilityIdentifier = "message-microphone"
            icon.contentMode = .scaleAspectFit
            icon.preferredSymbolConfiguration = .init(pointSize: 22, weight: .regular)
            addSubview(icon); addGestureRecognizer(recognizer)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func layoutSubviews() { super.layoutSubviews(); icon.frame = bounds.insetBy(dx: 10, dy: 10) }
        @objc private func touched(_ touch: Touch) {
            switch touch.state {
            case .began:
                guard available else { return }
                active = true; origin = touch.point; holding = false
                // A press on the hands-free Send control must never discard
                // that recording by starting a second hold.
                guard !busy else { return }
                let pending = DispatchWorkItem { [weak self] in
                    guard let self, self.active else { return }
                    self.holding = true; self.began()
                }
                self.pending = pending
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: pending)
            case .changed: if active && holding { moved(touch.point.x - origin.x) }
            case .ended: finish(cancel: false)
            case .cancelled, .failed: finish(cancel: true)
            default: break
            }
        }
        func finish(cancel: Bool) {
            guard active else { return }
            pending?.cancel(); pending = nil; active = false
            if holding { holding = false; if cancel { cancelled() } else { ended() } }
            else if !cancel { tap() }
        }
        override func accessibilityActivate() -> Bool { guard available else { return false }; tap(); return true }
    }
    private final class Touch: UIGestureRecognizer {
        var point = CGPoint.zero
        private var first: UITouch?
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard first == nil else { touches.forEach { ignore($0, for: event) }; return }
            guard let touch = touches.first else { state = .failed; return }
            first = touch; point = touch.location(in: nil); state = .began
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let first, touches.contains(first) else { return }
            point = first.location(in: nil); state = .changed
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let first, touches.contains(first) else { return }; state = .ended
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .cancelled }
        override func reset() { first = nil; super.reset() }
    }
}

@MainActor
final class ChatVoiceTranscriber {
    private var task: SFSpeechRecognitionTask?
    func transcribe(_ url: URL, requestPermission: Bool) async throws -> String {
        var status = SFSpeechRecognizer.authorizationStatus()
        if status == .notDetermined && requestPermission {
            status = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
        }
        guard status == .authorized, let recognizer = SFSpeechRecognizer(), recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition else {
            throw ChatVoiceError.transcriptionUnavailable
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        request.requiresOnDeviceRecognition = true
        return try await withCheckedThrowingContinuation { continuation in
            var completed = false
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard !completed else { return }
                    if let result, result.isFinal {
                        completed = true; self?.task = nil
                        continuation.resume(returning: result.bestTranscription.formattedString)
                    } else if let error {
                        completed = true; self?.task = nil
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
    }
}

enum ChatVoiceError: LocalizedError {
    case transcriptionUnavailable
    var errorDescription: String? { "Transcription isn't available. You can still play this voice message." }
}

struct ChatVoiceBubble: View {
    let attachment: ChatMediaAttachment
    let messageID: String
    var outgoing = false
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var player = CaptureAudio()
    @State private var transcribing = false
    @State private var transcriptionError: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    if !player.isPlaying { ChatVoicePlaybackCoordinator.claim(player) }
                    player.togglePlayback()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 19))
                        .frame(width: 38, height: 40)
                }.buttonStyle(.plain).accessibilityLabel(player.isPlaying ? "Pause voice message" : "Play voice message")
                    .accessibilityIdentifier("message.voice.play.\(messageID)")
                ChatVoiceWaveform(samples: player.samples,
                    progress: player.duration > 0 ? player.playbackTime / player.duration : 0,
                    ink: outgoing ? JournalStyle.background : Color.primary)
                    .frame(width: 125, height: 30)
                Text(Self.time(player.isPlaying ? player.playbackTime : attachment.duration ?? player.duration))
                    .font(.system(size: 12).monospacedDigit()).frame(minWidth: 32)
            }
            if let text = attachment.transcription, !text.isEmpty { Text(text).font(.system(size: 14)).textSelection(.enabled) }
            else {
                Button {
                    guard let url = MediaLibrary.shared.url(for: attachment.filename) else { return }
                    transcribing = true
                    Task {
                        do {
                            let text = try await ChatVoiceTranscriber().transcribe(url, requestPermission: true)
                            store.updateMessageTranscription(text, messageID: messageID)
                        } catch { transcriptionError = error.localizedDescription }
                        transcribing = false
                    }
                } label: {
                    HStack(spacing: 5) {
                        if transcribing { ProgressView().controlSize(.mini) }
                        else { Image(systemName: "text.bubble") }
                        Text(transcribing ? "Transcribing…" : "Transcribe")
                    }.font(.system(size: 12)).opacity(0.75)
                }.buttonStyle(.plain).disabled(transcribing).accessibilityIdentifier("message.voice.transcribe.\(messageID)")
            }
            if let transcriptionError { Text(transcriptionError).font(.caption).opacity(0.7) }
        }.padding(12).frame(maxWidth: 265, alignment: .leading)
            .onAppear {
                guard let url = MediaLibrary.shared.url(for: attachment.filename) else { return }
                player.recordingURL = url; player.duration = attachment.duration ?? ((try? AVAudioPlayer(contentsOf: url).duration) ?? 0)
                if let waveform = attachment.waveform, !waveform.isEmpty { player.samples = waveform }
                else { player.loadWaveform(url) }
            }
            .onChange(of: attachment.waveform) { _, samples in if let samples { player.samples = samples } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { player.pause() } }
            .onDisappear { ChatVoicePlaybackCoordinator.release(player) } // Never discard a persisted attachment.
    }
    static func time(_ seconds: Double) -> String {
        let value = Int(max(0, seconds.isFinite ? seconds : 0))
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}


@MainActor
enum ChatVoicePlaybackCoordinator {
    private static weak var current: CaptureAudio?
    static func claim(_ player: CaptureAudio) {
        if current !== player { current?.pause(); current = player }
    }
    static func pauseAll() { current?.pause(); current = nil }
    static func release(_ player: CaptureAudio) {
        player.pause()
        if current === player { current = nil }
    }
}


/// The chat bubble supplies its ink explicitly. Canvas's semantic .primary
/// does not inherit a parent's foregroundStyle the way Text does.
struct ChatVoiceWaveform: View {
    let samples: [Double]
    var progress: Double = 0
    let ink: Color
    var body: some View {
        Canvas { context, size in
            let recent = Array(samples.suffix(64))
            let values = [Double](repeating: 0.02, count: max(0, 64 - recent.count)) + recent
            let step = size.width / CGFloat(values.count)
            for (index, raw) in values.enumerated() {
                let value = raw.isFinite ? min(1, max(0, raw)) : 0
                let height = max(3, CGFloat(value) * size.height)
                let rect = CGRect(x: CGFloat(index) * step, y: (size.height - height) / 2,
                                  width: max(1, step * 0.55), height: height)
                let opacity = progress > 0 && Double(index) / Double(values.count) > progress ? 0.3 : 0.9
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(ink.opacity(opacity)))
            }
        }.accessibilityHidden(true)
    }
}
