import AVFoundation
import Foundation

/// Unique leases prevent an older dismissed composer from deactivating a newer capture session.
/// Audio-session configuration never runs on the main thread.
final class CaptureAudioSession: @unchecked Sendable {
    static let shared = CaptureAudioSession()
    private let queue = DispatchQueue(label: "journal.audio-session", qos: .userInitiated)
    private var leases: [UUID: Bool] = [:]
    private var recordingCategory: Bool?

    func acquire(recording: Bool, voiceCall: Bool = false) async throws -> UUID {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let lease = try self.addLease(recording: recording)
                    if voiceCall {
                        do { try AVAudioSession.sharedInstance().setMode(.voiceChat) }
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
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            self.recordingCategory = nil
        }
    }

    private func addLease(recording: Bool) throws -> UUID {
        let needsRecording = recording || leases.values.contains(true)
        let session = AVAudioSession.sharedInstance()
        if recordingCategory != needsRecording {
            if needsRecording {
                try session.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker, .allowBluetoothHFP])
            } else { try session.setCategory(.playback, mode: .default) }
        }
        if leases.isEmpty { try session.setActive(true) }
        let lease = UUID()
        leases[lease] = recording
        recordingCategory = needsRecording
        return lease
    }
}
