import AVFoundation
import Foundation

/// Unique leases prevent an older dismissed composer from deactivating a newer capture session.
/// Audio-session configuration never runs on the main thread.
final class CaptureAudioSession: @unchecked Sendable {
    static let shared = CaptureAudioSession()
    private let queue = DispatchQueue(label: "journal.audio-session", qos: .userInitiated)
    private var leases: [UUID: Bool] = [:]
    private var recordingCategory: Bool?
    private var activityRevision = 0

    /// Configure the route while idle, without activating the microphone.
    func prepareForCapture() async {
        await withCheckedContinuation { continuation in
            queue.async {
                if self.leases.isEmpty {
                    do {
                        try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                        self.recordingCategory = true
                    } catch { self.recordingCategory = nil }
                }
                continuation.resume()
            }
        }
    }

    func acquire(recording: Bool, voiceCall: Bool = false) async throws -> UUID {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let lease = try self.addLease(recording: recording)
                    if voiceCall {
                        do {
                            let session = AVAudioSession.sharedInstance()
                            try session.setMode(.voiceChat)
                            try session.overrideOutputAudioPort(.speaker)
                        }
                        catch {
                            self.leases.removeValue(forKey: lease)
                            if self.leases.isEmpty {
                                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                                self.recordingCategory = nil
                            }
                            throw error
                        }
                    }
                    continuation.resume(returning: lease)
                }
                catch { continuation.resume(throwing: error) }
            }
        }
    }

    /// Only used by the camera's dedicated serial queue.
    func acquireOnCaptureQueue() throws -> UUID { try queue.sync { try addLease(recording: true) } }

    func release(_ lease: UUID) {
        queue.async {
            guard self.leases.removeValue(forKey: lease) != nil else { return }
            guard self.leases.isEmpty else { return }
            self.activityRevision += 1
            let revision = self.activityRevision
            self.queue.asyncAfter(deadline: .now() + 0.25) {
                guard self.leases.isEmpty, revision == self.activityRevision else { return }
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                self.recordingCategory = nil
            }
        }
    }

    private func addLease(recording: Bool) throws -> UUID {
        let needsRecording = recording || leases.values.contains(true)
        let session = AVAudioSession.sharedInstance()
        if recording && recordingCategory == true && session.mode == .voiceChat { try session.setMode(.default) }
        if recordingCategory != needsRecording {
            if needsRecording {
                try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            } else { try session.setCategory(.playback, mode: .default) }
        }
        if leases.isEmpty { try session.setActive(true) }
        if recording {
            if let microphone = session.availableInputs?.first(where: { $0.portType == .builtInMic }) { try session.setPreferredInput(microphone) }
            try session.overrideOutputAudioPort(.speaker)
        }
        let lease = UUID()
        activityRevision += 1
        leases[lease] = recording
        recordingCategory = needsRecording
        return lease
    }
}
