import AVFoundation
import Observation
import Speech

/// Oracle owns a temporary memo only. Nothing is sent to a server or journal.
@MainActor @Observable
final class OracleVoiceInput {
    let audio = CaptureAudio()
    private(set) var isPreparing = false
    private(set) var isTranscribing = false
    var error: String?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var recognition: SFSpeechRecognitionTask?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var continuation: CheckedContinuation<String, Error>?

    var isBusy: Bool { isPreparing || audio.isRecording || isTranscribing }

    func begin() async {
        cancel()
        error = nil
        let token = UUID(); generation = token
        isPreparing = true
        defer { if generation == token { isPreparing = false } }
        var status = SFSpeechRecognizer.authorizationStatus()
        if status == .notDetermined {
            status = await withCheckedContinuation { reply in
                SFSpeechRecognizer.requestAuthorization { reply.resume(returning: $0) }
            }
        }
        guard generation == token, !Task.isCancelled else { return }
        guard status == .authorized, let recognizer = SFSpeechRecognizer(),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            error = "On-device voice recognition isn't available. You can type your query below."
            return
        }
        ChatVoicePlaybackCoordinator.pauseAll()
        await audio.record()
        guard generation == token else { return }
        if let failure = audio.error { error = failure }
    }

    func finish() async -> String? {
        guard audio.isRecording else { return nil }
        let token = generation
        audio.stopRecording()
        guard audio.duration >= 0.25, let url = audio.recordingURL else {
            audio.discard(); error = "That was a little short. Try again, or type your query."; return nil
        }
        isTranscribing = true
        defer {
            if token == generation { isTranscribing = false; audio.discard() }
        }
        do {
            let text = try await transcribe(url)
            guard generation == token else { return nil }
            return text
        } catch {
            if generation == token && !(error is CancellationError) {
                self.error = "Couldn't transcribe that memo on this device. Try again, or type your query."
            }
            return nil
        }
    }

    func cancel() {
        generation = UUID()
        recognition?.cancel(); recognition = nil
        timeout?.cancel(); timeout = nil
        if let pending = continuation { continuation = nil; pending.resume(throwing: CancellationError()) }
        audio.discard()
        isPreparing = false; isTranscribing = false
    }

    private func transcribe(_ url: URL) async throws -> String {
        let token = generation
        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw OracleSpeechError.unavailable
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { reply in
                continuation = reply
                recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
                    Task { @MainActor in
                        guard let self, self.generation == token, self.continuation != nil else { return }
                        if let result, result.isFinal {
                            self.complete(.success(result.bestTranscription.formattedString))
                        } else if let error { self.complete(.failure(error)) }
                    }
                }
                timeout = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(25)); try Task.checkCancellation() }
                    catch { return }
                    guard let self, self.generation == token else { return }
                    self.complete(.failure(OracleSpeechError.unavailable))
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.generation == token else { return }
                self.cancel()
            }
        }
    }

    private func complete(_ result: Result<String, Error>) {
        guard let pending = continuation else { return }
        continuation = nil
        timeout?.cancel(); timeout = nil
        recognition?.cancel(); recognition = nil
        pending.resume(with: result)
    }
}

private enum OracleSpeechError: Error { case unavailable }
