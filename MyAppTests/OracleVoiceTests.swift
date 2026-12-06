import AVFoundation
import XCTest
@testable import MyApp

@MainActor final class OracleVoiceTests: XCTestCase {
    private func store() -> AppStore {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        var seed = AppStore.loadSeed(); seed.currentUserID = "evan"
        return AppStore(persistenceURL: root.appending(path: "state.json"), seed: seed)
    }
    private func recording() throws -> (OracleCallManifest, URL) {
        let manifest = OracleCallManifest(id: UUID().uuidString, ownerID: "matt", date: Date(), preferences: .init(),
            transcript: [.init(id: "a", speaker: .user, text: "Hello", startMilliseconds: 0, endMilliseconds: 500),
                         .init(id: "b", speaker: .assistant, text: "Hi there", startMilliseconds: 500, endMilliseconds: 1000)])
        let folder = try OracleCallArchive.prepare(manifest)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false))
        for (index, name) in ["microphone.caf", "assistant.caf"].enumerated() {
            var file: AVAudioFile? = try AVAudioFile(forWriting: folder.appending(path: name), settings: format.settings)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 24000))
            buffer.frameLength = 24000
            let samples = try XCTUnwrap(buffer.floatChannelData?[0])
            for frame in 0..<24000 {
                let active = index == 0 ? frame < 12000 : frame >= 12000
                samples[frame] = active ? sin(Float(frame) * 2 * .pi * Float(index == 0 ? 440 : 880) / 24000) * 0.2 : 0
            }
            try file?.write(from: buffer); file = nil
        }
        return (manifest, folder)
    }
    func testCallExportContainsBothSidesAtTheirOriginalTimes() async throws {
        let (_, folder) = try recording()
        let result = try await OracleCallArchive.mix(in: folder)
        XCTAssertEqual(result.duration, 1, accuracy: 0.1)
        let file = try AVAudioFile(forReading: folder.appending(path: "audio.m4a"))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        let count = Int(buffer.frameLength)
        func rms(_ range: Range<Int>) -> Double {
            sqrt(range.reduce(0.0) { $0 + Double(samples[$1] * samples[$1]) } / Double(range.count))
        }
        XCTAssertGreaterThan(rms((count / 8)..<(count * 3 / 8)), 0.05, "The caller must be audible.")
        XCTAssertGreaterThan(rms((count * 5 / 8)..<(count * 7 / 8)), 0.05, "The AI must be audible.")
    }
    func testSavedCallKeepsTranscriptOwnerAndPrivateAudienceWithoutDuplicating() async throws {
        let prepared = try recording()
        var manifest = prepared.0
        let folder = prepared.1
        manifest.questionID = "small-moment"
        manifest.questionText = QuestionMasterLibrary.question("small-moment")?.text
        let result = try await OracleCallArchive.mix(in: folder)
        let store = store()
        let old = store.state.seed.photos
        XCTAssertTrue(store.saveOracleCall(filename: result.filename, manifest: manifest, duration: result.duration))
        XCTAssertTrue(store.saveOracleCall(filename: result.filename, manifest: manifest, duration: result.duration))
        XCTAssertEqual(store.state.seed.photos.count, old.count + 1)
        let call = try XCTUnwrap(store.state.seed.photos.last)
        XCTAssertEqual(call.ownerID, "matt")
        XCTAssertEqual(call.oracleCall?.transcript, manifest.transcript)
        XCTAssertEqual(call.kind, .audio)
        XCTAssertEqual(store.state.tribe.posts[call.id]?.questionID, "small-moment")
        XCTAssertEqual(store.reflections.snapshot(for: "matt").awards.count, 1)
        XCTAssertTrue(store.reflections.snapshot(for: "evan").awards.isEmpty)
        XCTAssertNil(store.photo(call.id), "Other accounts cannot see a private call.")
        store.state.tribe.posts.removeValue(forKey: call.id)
        XCTAssertNil(store.photo(call.id), "Damaged metadata cannot expose a call.")
        XCTAssertTrue(store.switchAccount(to: "matt"))
        XCTAssertNotNil(store.photo(call.id))
        XCTAssertEqual(Array(store.state.seed.photos.prefix(old.count)), old)
    }
    func testUnfinishedCallRecoversOnceWithoutChangingExistingPosts() async throws {
        let (manifest, folder) = try recording()
        try Data("interrupted export".utf8).write(to: folder.appending(path: "audio.m4a"))
        let store = store()
        let before = store.state.seed.photos
        await store.recoverOracleCalls(identifiers: [manifest.id])
        await store.recoverOracleCalls(identifiers: [manifest.id])
        XCTAssertEqual(store.state.seed.photos.count, before.count + 1)
        XCTAssertEqual(Array(store.state.seed.photos.prefix(before.count)), before)
        let saved = try AppStore.decoder().decode(OracleCallManifest.self, from: Data(contentsOf: folder.appending(path: "call.json")))
        XCTAssertTrue(saved.completed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: "audio.m4a").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "microphone.caf").path))
    }
    func testDamagedOptionalCallMetadataDoesNotDiscardLegacyRecording() throws {
        let data = Data(#"{"id":"oracle-call-test","ownerID":"matt","filename":"old.m4a","date":"2026-12-05T12:00:00Z","kind":"audio","oracleCall":{"duration":"broken"}}"#.utf8)
        let post = try AppStore.decoder().decode(JournalPhoto.self, from: data)
        XCTAssertEqual(post.filename, "old.m4a")
        XCTAssertEqual(post.kind, .audio)
        XCTAssertNil(post.oracleCall)
    }
    func testTranscriptPreservesOverlappingSpeakersFragmentsAndDuplicateEvents() {
        let a = OracleTranscriptFragment(id: "1", speaker: .user, text: "I would", startMilliseconds: 0, endMilliseconds: 300)
        let b = OracleTranscriptFragment(id: "2", speaker: .assistant, text: "Mm-hmm.", startMilliseconds: 200, endMilliseconds: 400)
        let c = OracleTranscriptFragment(id: "3", speaker: .user, text: " like to talk.", startMilliseconds: 350, endMilliseconds: 800)
        let groups = OracleTranscriptBubble.groups([a, b, c, c])
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].text, "I would like to talk.")
        XCTAssertEqual(groups[1].text, "Mm-hmm.")
    }
    func testVoicePreferencesAreIndependentForEachAccount() throws {
        let suite = "oracle-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var preferences = OracleVoicePreferences.load(for: "evan", defaults: defaults)
        XCTAssertEqual(preferences.voice, "ripple")
        preferences.voice = "pearl"; preferences.accent = "British"; preferences.speakingStyle = "Calm"
        preferences.save(for: "evan", defaults: defaults)
        XCTAssertEqual(OracleVoicePreferences.load(for: "evan", defaults: defaults), preferences)
        XCTAssertEqual(OracleVoicePreferences.load(for: "matt", defaults: defaults).voice, "ripple")
    }
    func testRecordingStreakCountsDistinctDaysAndIgnoresPhotos() {
        let calendar = JournalCalendar.calendar
        let now = Date()
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
        let previous = calendar.date(byAdding: .day, value: -2, to: now)!
        let video = JournalPhoto(id: "1", ownerID: "a", filename: "a", date: yesterday, location: "", kind: .video)
        let audio = JournalPhoto(id: "2", ownerID: "a", filename: "b", date: previous, location: "", kind: .audio)
        let photo = JournalPhoto(id: "3", ownerID: "a", filename: "c", date: now, location: "", kind: .photo)
        XCTAssertEqual(ProfileRecordingStatistics.streak(for: [video, video, audio, photo], now: now), 2)
        XCTAssertEqual(ProfileRecordingStatistics.streak(for: [audio, photo], now: now), 0)
    }
}
