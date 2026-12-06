import AVFoundation
import Foundation

struct OracleVoicePreferences: Codable, Equatable {
    var voice = "ripple"
    var accent = "Australian"
    var speakingStyle = "Confident"
    static let voices = ["ripple", "pearl", "vesper", "halo", "meridian", "gleam", "stone", "willow"]
    static let accents = ["Australian", "British", "North American", "Irish"]
    static let styles = ["Confident", "Warm", "Calm", "Energetic"]

    static func load(for accountID: String, defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: "oracle.voice.\(accountID)"),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return Self(voice: voices.contains(value.voice) ? value.voice : "ripple",
                    accent: accents.contains(value.accent) ? value.accent : "Australian",
                    speakingStyle: styles.contains(value.speakingStyle) ? value.speakingStyle : "Confident")
    }
    func save(for accountID: String, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "oracle.voice.\(accountID)") }
    }
}

struct OracleTranscriptFragment: Codable, Hashable, Identifiable {
    let id: String
    let speaker: Speaker
    let text: String
    let startMilliseconds: Int
    let endMilliseconds: Int
    enum Speaker: String, Codable { case user, assistant }
}

struct OracleTranscriptBubble: Identifiable {
    let id: String
    let speaker: OracleTranscriptFragment.Speaker
    var text: String
    let startMilliseconds: Int
    var endMilliseconds: Int

    static func groups(_ fragments: [OracleTranscriptFragment]) -> [Self] {
        var groups: [Self] = []
        var latest: [OracleTranscriptFragment.Speaker: Int] = [:]
        var seen: Set<String> = []
        for fragment in fragments.sorted(by: { $0.startMilliseconds < $1.startMilliseconds }) where seen.insert(fragment.id).inserted {
            if let index = latest[fragment.speaker], fragment.startMilliseconds - groups[index].endMilliseconds <= 1500 {
                groups[index].text += fragment.text
                groups[index].endMilliseconds = max(groups[index].endMilliseconds, fragment.endMilliseconds)
            } else {
                latest[fragment.speaker] = groups.count
                groups.append(Self(id: fragment.id, speaker: fragment.speaker, text: fragment.text,
                                   startMilliseconds: fragment.startMilliseconds, endMilliseconds: fragment.endMilliseconds))
            }
        }
        return groups
    }
}

struct OracleCallMetadata: Codable, Hashable {
    let id: String
    let duration: Double
    let voice: String
    let accent: String
    let speakingStyle: String
    let transcript: [OracleTranscriptFragment]
}

struct OracleCallManifest: Codable {
    let id: String
    let ownerID: String
    let date: Date
    let preferences: OracleVoicePreferences
    var transcript: [OracleTranscriptFragment] = []
    var completed = false
    var questionID: String? = nil
    var questionText: String? = nil
}

struct ProfileRecordingStatistics: Equatable {
    let count: Int
    let seconds: Double
    let streak: Int

    static func streak(for recordings: [JournalPhoto], now: Date, calendar: Calendar = JournalCalendar.calendar) -> Int {
        let today = calendar.startOfDay(for: now)
        let days = Set(recordings.filter { $0.kind != .photo }.map { calendar.startOfDay(for: $0.date) }.filter { $0 <= today })
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        var cursor = days.contains(today) ? today : yesterday
        var count = 0
        while days.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }
}

actor RecordingDurationCache {
    static let shared = RecordingDurationCache()
    private var values: [URL: Double] = [:]
    func duration(_ url: URL) async -> Double? {
        if let cached = values[url] { return cached }
        guard let value = try? await AVURLAsset(url: url).load(.duration).seconds,
              value.isFinite, value >= 0 else { return nil }
        values[url] = value
        return value
    }
}

@MainActor
extension AppStore {
    @discardableResult
    func saveOracleCall(filename: String, manifest: OracleCallManifest, duration: Double) -> Bool {
        let id = "oracle-call-\(manifest.id)"
        let answered = manifest.transcript.contains { $0.speaker == .user && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let answeredQuestionID = answered ? manifest.questionID : nil
        guard UUID(uuidString: manifest.id) != nil, person(manifest.ownerID) != nil,
              filename == "OracleCalls/\(manifest.id)/audio.m4a",
              MediaLibrary.shared.url(for: filename) != nil, duration.isFinite, duration > 0 else { return false }
        if let existing = state.seed.photos.first(where: { $0.id == id }) {
            let matches = existing.ownerID == manifest.ownerID && existing.filename == filename
            if matches {
                reflections.complete(ownerID: manifest.ownerID, questionID: answeredQuestionID, answerID: id, duration: duration, countsForStreak: answered)
            }
            return matches
        }
        let metadata = OracleCallMetadata(id: manifest.id, duration: duration, voice: manifest.preferences.voice,
            accent: manifest.preferences.accent, speakingStyle: manifest.preferences.speakingStyle, transcript: manifest.transcript)
        var candidate = state
        candidate.seed.photos.append(JournalPhoto(id: id, ownerID: manifest.ownerID, filename: filename,
            date: manifest.date, location: "", kind: .audio, isReflection: true, oracleCall: metadata))
        candidate.tribe.posts[id] = PostContext(purpose: .dailyReflection, audience: .privateOnly,
                                               questionID: answeredQuestionID, questionText: answered ? manifest.questionText : nil,
                                               includeInBook: false, bookRecipientIDs: [], discoveryEligible: false)
        let saved = commitState(candidate)
        if saved {
            let award = reflections.complete(ownerID: manifest.ownerID, questionID: answeredQuestionID, answerID: id, duration: duration, countsForStreak: answered)
            if manifest.ownerID == me.id { recordingSaveEvent = RecordingSaveEvent(postID: id, kind: .audio, points: award?.points ?? 0) }
            if let photo = state.seed.photos.first(where: { $0.id == id }) { journal.enqueue(photo, store: self) }
        }
        return saved
    }

    func recoverOracleCalls(identifiers: Set<String>? = nil) async {
        guard !isCapturingMedia,
              let folders = try? FileManager.default.contentsOfDirectory(at: OracleCallArchive.root, includingPropertiesForKeys: nil) else { return }
        for folder in folders {
            if let identifiers, !identifiers.contains(folder.lastPathComponent) { continue }
            guard let data = try? Data(contentsOf: folder.appending(path: "call.json")),
                  var manifest = try? Self.decoder().decode(OracleCallManifest.self, from: data), !manifest.completed,
                  UUID(uuidString: manifest.id) != nil, folder.lastPathComponent == manifest.id,
                  let recording = try? await OracleCallArchive.mix(in: folder),
                  saveOracleCall(filename: recording.filename, manifest: manifest, duration: recording.duration) else { continue }
            manifest.completed = true
            try? OracleCallArchive.checkpoint(manifest, in: folder)
            for name in ["microphone.caf", "assistant.caf"] { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
        }
    }
}
