import AVFoundation
import XCTest
@testable import MyApp

@MainActor final class ChatVoiceHardwareTests: XCTestCase {
    func testMicrophoneProducesAPlayableChatAttachmentWithoutPublishingAPost() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Requires the physical microphone; Simulator covers recording interaction separately.")
        #else
        guard AVAudioApplication.shared.recordPermission == .granted else { throw XCTSkip("Microphone must already be authorized.") }
        let voice = ChatVoiceRecorder()
        defer { voice.cancel() }
        voice.begin(locked: false)
        for _ in 0..<100 where !voice.audio.isRecording && voice.isBusy { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(voice.audio.isRecording, voice.audio.error ?? "Microphone did not start.")
        try await Task.sleep(for: .milliseconds(800))
        let state = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "state.json")
        defer { try? FileManager.default.removeItem(at: state.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: state)
        let originals = store.state.seed.photos.map(\.id)
        var filename: String?
        var messageID: String?
        var sendError: Error?
        voice.finish { clip in
            do {
                let storedName = try MediaLibrary.shared.storeChatMedia(clip.url, kind: .audio)
                filename = storedName
                messageID = store.sendMessage("", to: "tristan", attachment: ChatMediaAttachment(filename: storedName, kind: .audio,
                    duration: clip.duration, waveform: clip.waveform))
            } catch { sendError = error }
        }
        XCTAssertNil(sendError)
        let stored = try XCTUnwrap(filename.flatMap { MediaLibrary.shared.url(for: $0) })
        defer { try? FileManager.default.removeItem(at: stored) }
        XCTAssertNotNil(messageID)
        XCTAssertFalse(voice.isBusy)
        XCTAssertNil(voice.audio.recordingURL, "The copied sent attachment must survive temporary recorder cleanup.")
        XCTAssertEqual(store.state.seed.photos.map(\.id), originals)
        XCTAssertGreaterThan(try AVAudioPlayer(contentsOf: stored).duration, 0.5)
        #endif
    }
}
