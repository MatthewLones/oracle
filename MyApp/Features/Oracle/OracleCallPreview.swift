#if DEBUG && targetEnvironment(simulator)
import AVFoundation
import Foundation

@MainActor enum OracleCallPreview {
    static func install(in store: AppStore) {
        guard ProcessInfo.processInfo.arguments.contains("--oracle-call-preview") else { return }
        let manifest = OracleCallManifest(id: UUID().uuidString, ownerID: store.me.id, date: store.displayDate,
            preferences: .init(), transcript: [
                .init(id: "preview-user", speaker: .user, text: "Can you hear me?", startMilliseconds: 0, endMilliseconds: 1000),
                .init(id: "preview-assistant", speaker: .assistant, text: "Yes, I can hear you.", startMilliseconds: 1200, endMilliseconds: 2500)
            ], completed: true)
        do {
            let source = try CapturePreviewFixtures.audio()
            defer { try? FileManager.default.removeItem(at: source) }
            let folder = try OracleCallArchive.prepare(manifest)
            let target = folder.appending(path: "audio.m4a")
            try FileManager.default.copyItem(at: source, to: target)
            let duration = try AVAudioPlayer(contentsOf: target).duration
            _ = store.saveOracleCall(filename: "OracleCalls/\(manifest.id)/audio.m4a", manifest: manifest, duration: duration)
        } catch { store.errorMessage = "The Simulator call preview could not be prepared." }
    }
}
#endif
