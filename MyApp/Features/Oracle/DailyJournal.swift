import Foundation
import Observation
import CryptoKit

struct JournalTranscriptSegment: Codable, Hashable, Identifiable {
    let id: String
    let start: Double
    let end: Double
    let text: String
}

struct JournalRecording: Codable, Identifiable {
    enum Status: String, Codable { case pending, processing, ready, failed }
    let id: String
    let ownerID: String
    let date: Date
    let filename: String
    var segments: [JournalTranscriptSegment] = []
    var bullets: [SummaryBullet] = []
    var status = Status.pending
    var error: String?
}

struct DailyJournalDay: Identifiable {
    let date: Date
    let bullets: [SummaryBullet]
    var demo = false
    var pending = false
    var failed = false
    var id: String { "\(date.timeIntervalSince1970)-\(demo)" }
}

struct JournalDemoSource: Decodable, Identifiable {
    struct Cue: Decodable { let text: String; let seconds: Double }
    let id: String
    let offset: Int
    let filename: String
    let duration: Double
    let bullets: [Cue]
    static let all: [Self] = {
        guard let url = Bundle.main.url(forResource: "manifest", withExtension: "json", subdirectory: "Media/JournalDemo"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Self].self, from: data)) ?? []
    }()
    func date(relativeTo today: Date) -> Date {
        JournalCalendar.calendar.date(byAdding: .day, value: offset, to: JournalCalendar.calendar.startOfDay(for: today)) ?? today
    }
    func photo(ownerID: String, today: Date) -> JournalPhoto {
        JournalPhoto(id: id, ownerID: ownerID, filename: filename, date: date(relativeTo: today), location: "", kind: .audio)
    }
    func day(relativeTo today: Date) -> DailyJournalDay {
        DailyJournalDay(date: date(relativeTo: today), bullets: bullets.enumerated().map { index, cue in
            SummaryBullet(id: "\(id)-\(index)", text: cue.text, reference: SourceReference(postID: id, seconds: cue.seconds))
        }, demo: true)
    }
}

@MainActor @Observable
final class DailyJournalStore {
    private(set) var recordings: [String: JournalRecording] = [:]
    private(set) var processing = false
    let automaticProcessing: Bool
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private var baseline: [String: Set<String>] = [:]

    init(directory: URL, automaticProcessing: Bool) {
        self.directory = directory; self.automaticProcessing = automaticProcessing
        if let data = try? Data(contentsOf: directory.appending(path: "baseline.json")),
           let value = try? JSONDecoder().decode([String: Set<String>].self, from: data) { baseline = value }
        for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] where file.lastPathComponent != "baseline.json" {
            if let data = try? Data(contentsOf: file), var recording = try? AppStore.decoder().decode(JournalRecording.self, from: data) {
                if recording.status == .processing { recording.status = .pending }
                recordings[recording.id] = recording
            }
        }
    }
    func prepareBaseline(people: [Person], photos: [JournalPhoto]) {
        var changed = false
        for person in people where baseline[person.id] == nil {
            baseline[person.id] = Set(photos.filter { $0.ownerID == person.id }.map(\.id)); changed = true
        }
        if changed {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(baseline) { try? data.write(to: directory.appending(path: "baseline.json"), options: .atomic) }
        }
    }
    func enqueue(_ photo: JournalPhoto, store: AppStore) {
        guard photo.kind != .photo, recordings[photo.id] == nil else { return }
        let record = JournalRecording(id: photo.id, ownerID: photo.ownerID, date: photo.date, filename: photo.filename)
        persist(record)
        if automaticProcessing { Task { await processPending(store: store) } }
    }
    func processPending(store: AppStore, endpoint: OracleBackendEndpoint? = nil) async {
        guard !processing, automaticProcessing || endpoint != nil else { return }
        processing = true
        defer { processing = false }
        for photo in store.state.seed.photos where photo.ownerID == store.me.id && photo.kind != .photo
            && !(baseline[photo.ownerID] ?? []).contains(photo.id) && recordings[photo.id] == nil {
            persist(JournalRecording(id: photo.id, ownerID: photo.ownerID, date: photo.date, filename: photo.filename))
        }
        while let next = recordings.values.filter({ $0.ownerID == store.me.id && $0.status == .pending }).sorted(by: { $0.date < $1.date }).first {
            guard let photo = store.state.seed.photos.first(where: { $0.id == next.id && $0.ownerID == next.ownerID }) else {
                recordings.removeValue(forKey: next.id); continue
            }
            var record = next; record.status = .processing; record.error = nil; persist(record)
            do {
                let service = JournalProcessingService(endpoint: try endpoint ?? .current())
                if record.segments.isEmpty {
                    if let call = photo.oracleCall {
                        record.segments = Self.callerSegments(call)
                    } else {
                        guard let url = MediaLibrary.shared.url(for: photo.filename) else { throw JournalProcessingError.sourceMissing }
                        record.segments = try await service.transcribe(url)
                    }
                    persist(record)
                }
                record.bullets = try await service.summarize(record.segments, postID: photo.id)
                record.status = .ready; persist(record)
            } catch {
                record.status = .failed
                record.error = (error as? JournalProcessingError)?.localizedDescription ?? "Connect your Mac to finish this journal entry."
                persist(record)
            }
            if Task.isCancelled { return }
        }
    }
    static func callerSegments(_ call: OracleCallMetadata) -> [JournalTranscriptSegment] {
        OracleTranscriptBubble.groups(call.transcript.filter { $0.speaker == .user }).filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map {
            JournalTranscriptSegment(id: $0.id, start: Double($0.startMilliseconds) / 1000,
                end: Double($0.endMilliseconds) / 1000, text: $0.text)
        }
    }
    func retry(ownerID: String, on day: Date, store: AppStore) {
        for var recording in recordings.values where recording.ownerID == ownerID
            && JournalCalendar.calendar.isDate(recording.date, inSameDayAs: day) && recording.status == .failed {
            recording.status = .pending; recording.error = nil; persist(recording)
        }
        Task { await processPending(store: store) }
    }
    func days(ownerID: String, validPostIDs: Set<String>, today: Date) -> [DailyJournalDay] {
        let records = recordings.values.filter { $0.ownerID == ownerID && validPostIDs.contains($0.id) }
        let groups = Dictionary(grouping: records) { JournalCalendar.calendar.startOfDay(for: $0.date) }
        var days = groups.map { day, records in
            DailyJournalDay(date: day, bullets: records.sorted { $0.date < $1.date }.flatMap(\.bullets),
                pending: records.contains { $0.status == .pending || $0.status == .processing }, failed: records.contains { $0.status == .failed })
        }
        for demo in JournalDemoSource.all {
            let day = demo.day(relativeTo: today)
            if groups[day.date] == nil { days.append(day) }
        }
        return days.sorted { $0.date > $1.date }
    }
    func persist(_ recording: JournalRecording) {
        recordings[recording.id] = recording
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let key = SHA256.hash(data: Data(recording.id.utf8)).map { String(format: "%02x", $0) }.joined()
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(recording).write(to: directory.appending(path: key + ".json"), options: .atomic)
        } catch { /* The original recording remains durable and can be indexed again. */ }
    }
    #if DEBUG && targetEnvironment(simulator)
    func resetPreview(people: [Person], photos: [JournalPhoto]) {
        try? FileManager.default.removeItem(at: directory); recordings = [:]; baseline = [:]
        prepareBaseline(people: people, photos: photos)
    }
    #endif
}

@MainActor extension AppStore {
    func journalSource(_ reference: SourceReference) -> JournalPhoto? {
        if let real = photo(reference.postID), canView(real) { return real }
        return JournalDemoSource.all.first { $0.id == reference.postID }?.photo(ownerID: me.id, today: displayDate)
    }
}
