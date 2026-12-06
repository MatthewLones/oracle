import AVFoundation
import Observation
import SwiftUI

@MainActor
@Observable
final class CaptureAudio: NSObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var lease: UUID?
    private var generation = 0
    private var playbackTask: Task<Void, Never>?
    private var waveformTask: Task<Void, Never>?
    @ObservationIgnored private var interruptionObservation: CaptureAudioInterruptionObserver?
    var recordingURL: URL?
    var isRecording = false
    var isRequestingPermission = false
    var isPlaying = false
    var level: Double = 0
    var duration: TimeInterval = 0
    var playbackTime: TimeInterval = 0
    var samples: [Double] = []
    var error: String?

    override init() {
        super.init()
        interruptionObservation = CaptureAudioInterruptionObserver { [weak self] in
            // The observer is delivered on OperationQueue.main; handle it before another capture can start.
            MainActor.assumeIsolated { self?.interruptionBegan() }
        }
    }

    private func interruptionBegan() {
        guard isRecording || isPlaying || isRequestingPermission || lease != nil || playbackTask != nil else { return }
        let wasRecording = isRecording
        cancelPendingRecording()
        if isRecording { stopRecording() }
        pause()
        if wasRecording { error = "Audio was interrupted. You can listen back or record again." }
    }

    func record() async {
        guard !Task.isCancelled, !isRecording, !isRequestingPermission else { return }
        discard()
        generation += 1
        let request = generation
        isRequestingPermission = true
        defer { if request == generation { isRequestingPermission = false } }
        error = nil
        let granted: Bool
        switch AVAudioApplication.shared.recordPermission {
        case .granted: granted = true
        case .denied: granted = false
        default: granted = await AVAudioApplication.requestRecordPermission()
        }
        guard request == generation, !Task.isCancelled else { return }
        guard granted else { error = "Allow microphone access in Settings to record a voice note."; return }
        do {
            let acquired = try await CaptureAudioSession.shared.acquire(recording: true)
            guard request == generation, !Task.isCancelled else { CaptureAudioSession.shared.release(acquired); return }
            lease = acquired
            let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("m4a")
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ])
            recorder.delegate = self
            recorder.isMeteringEnabled = true
            guard recorder.record() else { throw CaptureFailure.unavailable }
            self.recorder = recorder
            recordingURL = url
            isRecording = true
            startMetering()
        } catch {
            guard request == generation else { return }
            self.error = error.localizedDescription
            releaseSession()
        }
    }

    func cancelPendingRecording() {
        generation += 1
        isRequestingPermission = false
    }

    func stopRecording() {
        guard isRecording else { cancelPendingRecording(); return }
        duration = max(duration, recorder?.currentTime ?? 0)
        recorder?.stop()
        recorder = nil
        isRecording = false
        stopMetering()
        releaseSession()
        if let recordingURL { loadWaveform(recordingURL) }
    }

    func togglePlayback() {
        if isPlaying { pause(); return }
        guard let recordingURL else { return }
        playbackTask?.cancel()
        generation += 1
        let request = generation
        playbackTask = Task { [weak self] in
            guard let self else { return }
            do {
                let acquired = try await CaptureAudioSession.shared.acquire(recording: false)
                guard request == self.generation, !Task.isCancelled else { CaptureAudioSession.shared.release(acquired); return }
                self.lease = acquired
                if self.player == nil {
                    self.player = try AVAudioPlayer(contentsOf: recordingURL)
                    self.player?.delegate = self
                    self.player?.isMeteringEnabled = true
                }
                guard self.player?.play() == true else { throw CaptureFailure.unavailable }
                self.isPlaying = true
                self.duration = self.player?.duration ?? self.duration
                self.startMetering()
            } catch {
                guard request == self.generation else { return }
                self.error = error.localizedDescription
                self.releaseSession()
            }
        }
    }

    func pause() {
        generation += 1
        isRequestingPermission = false
        playbackTask?.cancel()
        playbackTask = nil
        player?.pause()
        isPlaying = false
        stopMetering()
        releaseSession()
    }

    func discard() {
        cancelPendingRecording()
        stopRecording()
        pause()
        waveformTask?.cancel()
        waveformTask = nil
        player = nil
        if let recordingURL { try? FileManager.default.removeItem(at: recordingURL) }
        recordingURL = nil
        duration = 0
        playbackTime = 0
        samples = []
    }

    func loadWaveform(_ url: URL) {
        waveformTask?.cancel()
        waveformTask = Task { [weak self] in
            let values = await Task.detached(priority: .utility) { Self.waveformSamples(url) }.value
            guard !Task.isCancelled, let self, self.recordingURL == url else { return }
            self.samples = values
        }
    }

    nonisolated static func waveformSamples(_ url: URL, count: Int = 64) -> [Double] {
        guard count > 0, let file = try? AVAudioFile(forReading: url), file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096) else { return [] }
        var peaks = [Double](repeating: 0, count: count)
        var position: Int64 = 0
        while position < file.length {
            do { try file.read(into: buffer) } catch { break }
            guard buffer.frameLength > 0, let channel = buffer.floatChannelData?[0] else { break }
            for index in 0..<Int(buffer.frameLength) {
                let bucket = min(count - 1, Int((position + Int64(index)) * Int64(count) / file.length))
                peaks[bucket] = max(peaks[bucket], min(1, Double(abs(channel[index])) * 3))
            }
            position += Int64(buffer.frameLength)
        }
        return peaks
    }

    private func startMetering() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let recorder = self.recorder, self.isRecording {
                    recorder.updateMeters()
                    self.level = Self.normalized(recorder.averagePower(forChannel: 0))
                    self.duration = recorder.currentTime
                    self.samples.append(self.level)
                    if self.samples.count > 64 { self.samples.removeFirst(self.samples.count - 64) }
                } else if let player = self.player, self.isPlaying {
                    player.updateMeters()
                    self.level = Self.normalized(player.averagePower(forChannel: 0))
                    self.playbackTime = player.currentTime
                }
            }
        }
    }

    private func stopMetering() { timer?.invalidate(); timer = nil; level = 0 }
    private func releaseSession() {
        if let lease { CaptureAudioSession.shared.release(lease); self.lease = nil }
    }
    private static func normalized(_ decibels: Float) -> Double { min(1, max(0, (Double(decibels) + 55) / 55)) }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let identifier = ObjectIdentifier(player)
        Task { @MainActor in
            guard let current = self.player, ObjectIdentifier(current) == identifier else { return }
            self.isPlaying = false; self.player = nil; self.playbackTime = 0
            self.stopMetering(); self.releaseSession()
        }
    }
    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let identifier = ObjectIdentifier(recorder)
        Task { @MainActor in
            guard let current = self.recorder, ObjectIdentifier(current) == identifier, self.isRecording else { return }
            self.stopRecording()
            if !flag { self.discard(); self.error = "The recording was interrupted. Please try again." }
        }
    }
    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        let identifier = ObjectIdentifier(recorder)
        let message = error?.localizedDescription ?? "The recording was interrupted. Please try again."
        Task { @MainActor in
            guard let current = self.recorder, ObjectIdentifier(current) == identifier else { return }
            self.stopRecording()
            self.error = message
        }
    }
}

struct AudioWaveform: View {
    let samples: [Double]
    var progress: Double = 0
    var body: some View {
        Canvas { context, size in
            let recent = Array(samples.suffix(64))
            let values = [Double](repeating: 0.02, count: max(0, 64 - recent.count)) + recent
            let step = size.width / CGFloat(values.count)
            for (index, value) in values.enumerated() {
                let height = max(3, CGFloat(value) * size.height)
                let rect = CGRect(x: CGFloat(index) * step, y: (size.height - height) / 2, width: max(2, step * 0.55), height: height)
                let opacity = progress > 0 && Double(index) / Double(values.count) > progress ? 0.28 : 0.85
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(.primary.opacity(opacity)))
            }
        }.accessibilityHidden(true)
    }
}

struct JournalAudioPlayer: View {
    let url: URL
    let active: Bool
    @State private var audio = CaptureAudio()
    var body: some View {
        VStack(spacing: 24) {
            AudioWaveform(samples: audio.samples, progress: audio.duration > 0 ? audio.playbackTime / audio.duration : 0)
                .frame(height: 110).padding(.horizontal, 32)
            Text(Self.elapsed(audio.isPlaying ? audio.playbackTime : audio.duration))
                .font(.system(.title2, design: .monospaced))
            Button { audio.togglePlayback() } label: {
                Label(audio.isPlaying ? "Pause recording" : "Play recording", systemImage: audio.isPlaying ? "pause.fill" : "play.fill")
                    .font(.headline).padding(.horizontal, 22).padding(.vertical, 14)
                    .background(.white.opacity(0.12), in: Capsule())
            }.buttonStyle(.plain).accessibilityIdentifier("play-audio")
            if let error = audio.error { Text(error).font(.footnote).foregroundStyle(.secondary).padding(.horizontal) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            audio.recordingURL = url
            audio.duration = (try? AVAudioPlayer(contentsOf: url).duration) ?? 0
            audio.loadWaveform(url)
        }
        .onChange(of: active) { _, active in if !active { audio.pause() } }
        .onDisappear { audio.pause() }
    }
    private static func elapsed(_ time: TimeInterval) -> String {
        String(format: "%02d:%02d", Int(time) / 60, Int(time) % 60)
    }
}


/// Owns notification cleanup without accessing main-actor model properties from deinit.
private final class CaptureAudioInterruptionObserver {
    private let token: NSObjectProtocol
    init(handler: @escaping @Sendable () -> Void) {
        token = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(), queue: .main) { notification in
                guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
                handler()
            }
    }
    deinit { NotificationCenter.default.removeObserver(token) }
}
