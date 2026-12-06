import Foundation
import Observation
import UIKit

@MainActor @Observable
final class OracleMemoRecorder {
    let audio = CaptureAudio()
    private(set) var isBusy = false
    private(set) var saving = false
    private(set) var lastSavedRecordingID: String?
    var errorMessage: String?
    @ObservationIgnored private var store: AppStore?
    @ObservationIgnored private var question: ReflectionQuestion?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var media: PublicationMedia?
    @ObservationIgnored private var identifier = UUID().uuidString
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var previousIdleTimer = false

    func toggle(store: AppStore, question: ReflectionQuestion?) {
        if isBusy { finish() }
        else {
            guard !store.isCapturingMedia else { return }
            self.store = store; self.question = question
            identifier = UUID().uuidString; media = nil; errorMessage = nil
            let request = UUID(); generation = request
            isBusy = true; store.isCapturingMedia = true
            previousIdleTimer = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
            OracleFeedback.play(.start, haptics: store.state.hapticsEnabled)
            task = Task {
                await Task.yield()
                #if DEBUG && targetEnvironment(simulator)
                if CapturePreviewFixtures.requestedKind == .audio {
                    do {
                        audio.recordingURL = try CapturePreviewFixtures.audio()
                        audio.duration = 2; audio.isRecording = true
                    } catch { errorMessage = "Couldn't load the Simulator recording."; release() }
                    return
                }
                #endif
                await audio.record()
                guard generation == request else { return }
                if !audio.isRecording {
                    errorMessage = audio.error
                    release()
                }
            }
        }
    }
    func finish() {
        guard isBusy, !saving else { return }
        saving = true
        generation = UUID()
        task?.cancel(); audio.cancelPendingRecording(); audio.stopRecording()
        defer { saving = false }
        guard let store, let url = audio.recordingURL else { release(); return }
        do {
            if media == nil { media = PublicationMedia(filename: try MediaLibrary.shared.storeAudio(url), kind: .audio, date: Date()) }
            guard let media, store.saveRecording(media, id: identifier, purpose: question == nil ? .dailyReflection : .note,
                questionID: question?.id, questionText: question?.text) else {
                errorMessage = store.errorMessage ?? "Couldn't save this recording. Tap the orb to try again."; return
            }
            lastSavedRecordingID = "publication-\(identifier)-0"
            OracleFeedback.play(.stop, haptics: store.state.hapticsEnabled)
            audio.discard(); release()
        } catch { errorMessage = "Couldn't save this recording. Tap the orb to try again." }
    }
    private func release() {
        store?.isCapturingMedia = false; isBusy = false
        UIApplication.shared.isIdleTimerDisabled = previousIdleTimer
        store = nil; question = nil
    }
}
