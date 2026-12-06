import AVFoundation
import Foundation
import Observation
import UIKit

@MainActor @Observable
final class OracleCallController {
    enum Phase { case idle, connecting, active, saving }
    private(set) var phase = Phase.idle
    private(set) var microphoneLevel = 0.0
    private(set) var assistantLevel = 0.0
    private(set) var fragments: [OracleTranscriptFragment] = []
    var errorMessage: String?
    private(set) var diagnosticCode: String?
    private(set) var lastSavedRecordingID: String?
    var isBusy: Bool { phase != .idle }
    var activity: Double { max(microphoneLevel, assistantLevel) }

    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    @ObservationIgnored private var networkSession: URLSession?
    @ObservationIgnored private var audio: OracleCallAudio?
    @ObservationIgnored private var audioPreparation: Task<Void, Error>?
    private(set) var hasAssistantAudio = false
    @ObservationIgnored private var lease: UUID?
    @ObservationIgnored private var store: AppStore?
    @ObservationIgnored private var manifest: OracleCallManifest?
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var receiver: Task<Void, Never>?
    @ObservationIgnored private var sender: Task<Void, Never>?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var checkpoint: Task<Void, Never>?
    @ObservationIgnored private var finishTask: Task<Void, Never>?
    @ObservationIgnored private var outgoing: AsyncStream<Data>.Continuation?
    @ObservationIgnored private var previousIdleTimer = false
    @ObservationIgnored private var interruption: NSObjectProtocol?
    @ObservationIgnored private let injectedEndpoint: OracleBackendEndpoint?
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    init(endpoint: OracleBackendEndpoint? = nil) { injectedEndpoint = endpoint }

    func toggle(store: AppStore, question: ReflectionQuestion? = nil) {
        if phase == .idle { start(store: store, question: question) }
        else if phase != .saving { end() }
    }

    private func start(store: AppStore, question: ReflectionQuestion?) {
        guard phase == .idle, !store.isCapturingMedia else { return }
        phase = .connecting; errorMessage = nil; fragments = []
        OracleFeedback.beginCalling()
        diagnosticCode = nil
        microphoneLevel = 0; assistantLevel = 0; hasAssistantAudio = false
        self.store = store
        store.isCapturingMedia = true
        previousIdleTimer = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        let requestID = UUID(); generation = requestID
        let preferences = OracleVoicePreferences.load(for: store.me.id)
        let accountID = store.me.id
        let context = OracleCallContext.make(store: store)
        let opening = question ?? store.availableReflectionQuestions.first
        startTask = Task {
            do {
                let endpoint = try injectedEndpoint ?? OracleBackendEndpoint.current()
                let configuration = URLSessionConfiguration.ephemeral
                configuration.timeoutIntervalForRequest = 12
                configuration.timeoutIntervalForResource = 22
                configuration.waitsForConnectivity = true
                configuration.urlCache = nil
                let session = URLSession(configuration: configuration)
                networkSession = session
                let allowed = await AVAudioApplication.requestRecordPermission()
                guard generation == requestID, !Task.isCancelled else { return }
                guard allowed else { throw OracleCallError.message("Allow microphone access in Settings to start a call.") }
                manifest = OracleCallManifest(id: UUID().uuidString, ownerID: accountID, date: Date(), preferences: preferences)
                manifest?.questionID = opening?.id; manifest?.questionText = opening?.text
                if let opening { store.reflections.remember(ownerID: accountID, questionID: opening.id) }
                audioPreparation = Task { try await self.prepareAudio(requestID: requestID) }
                var request = URLRequest(url: endpoint.socket)
                request.setValue("Bearer \(endpoint.token)", forHTTPHeaderField: "Authorization")
                let connection = session.webSocketTask(with: request)
                connection.maximumMessageSize = 1024 * 1024
                socket = connection; connection.resume()
                receiver = Task { await receive(connection, requestID: requestID) }
                var settings: [String: Any] = ["type": "oracle.start", "voice": preferences.voice, "accent": preferences.accent,
                                               "speakingStyle": preferences.speakingStyle]
                settings["caller"] = context.payload
                if let opening { settings["question"] = opening.text }
                try await send(settings, over: connection)
                timeout = Task {
                    try? await Task.sleep(for: .seconds(28))
                    if !Task.isCancelled, generation == requestID, phase == .connecting {
                        end(error: "The voice service did not connect in time.")
                    }
                }
            } catch {
                guard generation == requestID, !Task.isCancelled else { return }
                let issue = error as NSError
                diagnosticCode = "\(issue.domain):\(issue.code)"
                end(error: (error as? OracleCallError)?.localizedDescription ?? "Could not reach the voice service on your Mac.")
            }
        }
    }

    private func receive(_ connection: URLSessionWebSocketTask, requestID: UUID) async {
        do {
            while !Task.isCancelled, generation == requestID {
                let message = try await connection.receive()
                let data: Data
                switch message {
                case .data(let bytes): data = bytes
                case .string(let text): data = Data(text.utf8)
                @unknown default: continue
                }
                guard generation == requestID,
                      let event = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let type = event["type"] as? String else { continue }
                switch type {
                case "session.started":
                    guard phase == .connecting else { continue }
                    timeout?.cancel()
                    try await beginAudio(requestID: requestID, connection: connection)
                case "session.output_audio.delta":
                    if let delta = event["delta"] as? String, let bytes = Data(base64Encoded: delta), phase == .active { audio?.play(bytes) }
                case "session.input_transcript.delta", "session.output_transcript.delta":
                    acceptTranscript(event, speaker: type == "session.input_transcript.delta" ? .user : .assistant)
                case "oracle.error": end(error: event["message"] as? String ?? "The voice connection ended.")
                case "session.closed": if phase == .active || phase == .connecting { end() }
                default: break
                }
            }
        } catch {
            if generation == requestID, phase == .active || phase == .connecting {
                end(error: "The voice connection was interrupted.")
            }
        }
    }

    private func prepareAudio(requestID: UUID) async throws {
        guard let manifest else { return }
        let acquired = try await CaptureAudioSession.shared.acquire(recording: true, voiceCall: true)
        guard generation == requestID, !Task.isCancelled else { CaptureAudioSession.shared.release(acquired); return }
        lease = acquired
        let directory = try OracleCallArchive.prepare(manifest)
        folder = directory
        let pipeline = OracleCallAudio()
        audio = pipeline
        try await pipeline.prepare()
    }

    private func beginAudio(requestID: UUID, connection: URLSessionWebSocketTask) async throws {
        try await audioPreparation?.value
        guard generation == requestID, !Task.isCancelled, let pipeline = audio, let directory = folder else { return }
        let (stream, continuation) = AsyncStream<Data>.makeStream(bufferingPolicy: .bufferingOldest(50))
        outgoing = continuation
        pipeline.onMicrophone = { [weak self] bytes, level in
            let result = continuation.yield(bytes)
            Task { @MainActor [weak self] in
                guard let self, self.generation == requestID else { return }
                self.microphoneLevel = self.microphoneLevel * 0.65 + level * 0.35
                if case .dropped = result { self.end(error: "The voice connection is too slow.") }
            }
        }
        pipeline.onSpeakerLevel = { [weak self] level in
            Task { @MainActor [weak self] in
                guard let self, self.generation == requestID else { return }
                if level > 0.002, !self.hasAssistantAudio {
                    self.hasAssistantAudio = true
                    OracleFeedback.endCalling()
                }
                self.assistantLevel = self.assistantLevel * 0.65 + level * 0.35
            }
        }
        pipeline.onFailure = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.generation == requestID else { return }
                self.end(error: "Audio was interrupted.")
            }
        }
        sender = Task { [weak self] in
            do {
                for await bytes in stream {
                    guard let self, self.generation == requestID, !Task.isCancelled else { return }
                    try await self.send(["type": "session.input_audio.append", "audio": bytes.base64EncodedString()], over: connection)
                }
            } catch {
                if let self, self.generation == requestID { self.end(error: "The voice connection was interrupted.") }
            }
        }
        try await pipeline.start(in: directory)
        guard generation == requestID, !Task.isCancelled else { _ = await pipeline.stop(); return }
        phase = .active
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(), queue: .main) { [weak self] notification in
            guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            Task { @MainActor [weak self] in self?.end() }
        }
    }

    private func acceptTranscript(_ event: [String: Any], speaker: OracleTranscriptFragment.Speaker) {
        guard let text = event["delta"] as? String, !text.isEmpty else { return }
        let id = event["event_id"] as? String ?? UUID().uuidString
        guard !fragments.contains(where: { $0.id == id }) else { return }
        let start = max(0, (event["start_ms"] as? NSNumber)?.intValue ?? 0)
        let end = max(start, (event["end_ms"] as? NSNumber)?.intValue ?? start)
        fragments.append(OracleTranscriptFragment(id: id, speaker: speaker, text: text,
            startMilliseconds: start, endMilliseconds: end))
        manifest?.transcript = fragments
        guard checkpoint == nil else { return }
        checkpoint = Task {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled, let manifest, let folder { try? OracleCallArchive.checkpoint(manifest, in: folder) }
            checkpoint = nil
        }
    }

    func end(error: String? = nil) {
        guard phase == .connecting || phase == .active else { return }
        OracleFeedback.endCalling()
        audioPreparation?.cancel(); audioPreparation = nil
        phase = .saving; generation = UUID()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Save Oracle call") { [weak self] in
            Task { @MainActor [weak self] in self?.endBackgroundTask() }
        }
        manifest?.transcript = fragments
        if let manifest, let folder { try? OracleCallArchive.checkpoint(manifest, in: folder) }
        startTask?.cancel(); timeout?.cancel(); checkpoint?.cancel(); checkpoint = nil
        receiver?.cancel(); sender?.cancel(); outgoing?.finish(); outgoing = nil
        if let interruption { NotificationCenter.default.removeObserver(interruption); self.interruption = nil }
        finishTask = Task {
            let tracks = await audio?.stop()
            audio = nil
            if let socket {
                let closing = Task { try? await send(["type": "session.close"], over: socket) }
                try? await Task.sleep(for: .milliseconds(150))
                socket.cancel(with: .normalClosure, reason: nil)
                closing.cancel()
            }
            socket = nil; networkSession?.invalidateAndCancel(); networkSession = nil
            if let lease { CaptureAudioSession.shared.release(lease); self.lease = nil }
            var saveFailure: String?
            if let tracks, tracks.duration > 0, var manifest, let folder, let store {
                manifest.transcript = fragments
                do {
                    try OracleCallArchive.checkpoint(manifest, in: folder)
                    let result = try await OracleCallArchive.mix(in: folder)
                    guard store.saveOracleCall(filename: result.filename, manifest: manifest, duration: result.duration) else {
                        throw OracleCallError.message("The call is kept on this iPhone and will be added to your profile when saving is available.")
                    }
                    lastSavedRecordingID = "oracle-call-\(manifest.id)"
                    manifest.completed = true
                    try OracleCallArchive.checkpoint(manifest, in: folder)
                    for name in ["microphone.caf", "assistant.caf"] { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
                } catch {
                    saveFailure = "The call is kept on this iPhone and will be recovered when saving is available."
                }
            }
            store?.isCapturingMedia = false
            UIApplication.shared.isIdleTimerDisabled = previousIdleTimer
            phase = .idle; microphoneLevel = 0; assistantLevel = 0
            errorMessage = saveFailure ?? error
            self.manifest = nil; self.folder = nil; self.store = nil
            finishTask = nil
            endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }

    private func send(_ event: [String: Any], over socket: URLSessionWebSocketTask) async throws {
        let data = try JSONSerialization.data(withJSONObject: event)
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
    }
}

struct OracleBackendEndpoint {
    let health: URL
    let socket: URL
    let token: String
    static func current() throws -> Self {
        let info = Bundle.main.infoDictionary ?? [:]
        let host: String
        #if targetEnvironment(simulator)
        host = "127.0.0.1"
        #else
        host = info["OracleBackendHost"] as? String ?? ""
        #endif
        let port = info["OracleBackendPort"] as? String ?? "8787"
        let token = info["OracleDeviceToken"] as? String ?? ""
        guard !host.isEmpty, !host.contains("$"), !token.isEmpty, !token.contains("$"),
              let health = URL(string: "http://\(host):\(port)/health"),
              let socket = URL(string: "ws://\(host):\(port)/live") else {
            throw OracleCallError.message("Set up Oracle's voice service on your Mac first.")
        }
        return Self(health: health, socket: socket, token: token)
    }
}

enum OracleCallError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let value) = self { return value }; return nil }
}
