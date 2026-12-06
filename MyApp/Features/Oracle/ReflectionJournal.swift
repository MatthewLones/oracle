import Foundation
import Observation

struct ReflectionTier: Identifiable {
    let id: Int
    let name: String
    let symbol: String
    let threshold: Int
    static let all = [
        Self(id: 0, name: "Seed", symbol: "circle.dotted", threshold: 0),
        Self(id: 1, name: "Sprout", symbol: "leaf", threshold: 100),
        Self(id: 2, name: "Rooted", symbol: "leaf.fill", threshold: 250),
        Self(id: 3, name: "Branch", symbol: "tree", threshold: 500),
        Self(id: 4, name: "Canopy", symbol: "tree.fill", threshold: 900),
        Self(id: 5, name: "Bloom", symbol: "sun.max", threshold: 1500),
        Self(id: 6, name: "Evergreen", symbol: "sparkles", threshold: 2400)
    ]
    static func current(points: Int) -> Self { all.last { $0.threshold <= points } ?? all[0] }
    var next: Self { Self.all[min(id + 1, Self.all.count - 1)] }
    func progress(points: Int) -> Double {
        guard next.id != id else { return 1 }
        return min(1, max(0, Double(points - threshold) / Double(next.threshold - threshold)))
    }
}

struct ReflectionAward: Codable, Identifiable, Equatable {
    let id: String
    let ownerID: String
    let questionID: String?
    let points: Int
    let previousTotal: Int
    let date: Date
    var basePoints: Int? = nil
    var multiplier: Double? = nil
    var streakCount: Int? = nil
    var streakAdvanced: Bool? = nil
    var streakEligible: Bool? = nil
    var multiplierReason: String? = nil
    var displayedMultiplier: Double { multiplier ?? 1 }
    var displayedMultiplierReason: String {
        multiplierReason ?? (multiplier == nil ? "Saved with the points originally awarded." : "Standard points for saving a reflection.")
    }
    var total: Int { previousTotal + points }
}

struct ReflectionTextAnswer: Codable, Identifiable {
    let id: String
    let questionID: String
    let questionText: String
    let text: String
    let date: Date
}

struct ReflectionSnapshot: Codable {
    let ownerID: String
    var awards: [ReflectionAward] = []
    var textAnswers: [ReflectionTextAnswer] = []
    var rejectedIDs: Set<String> = []
    var offeredIDs: Set<String> = []
    var points: Int { awards.reduce(0) { $0 + $1.points } }
    var answeredIDs: Set<String> { Set(awards.compactMap(\.questionID)) }

    init(ownerID: String) { self.ownerID = ownerID }
    private enum CodingKeys: String, CodingKey { case ownerID, awards, textAnswers, rejectedIDs, offeredIDs }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        ownerID = try values.decode(String.self, forKey: .ownerID)
        awards = try values.decodeIfPresent([ReflectionAward].self, forKey: .awards) ?? []
        textAnswers = try values.decodeIfPresent([ReflectionTextAnswer].self, forKey: .textAnswers) ?? []
        rejectedIDs = try values.decodeIfPresent(Set<String>.self, forKey: .rejectedIDs) ?? []
        offeredIDs = try values.decodeIfPresent(Set<String>.self, forKey: .offeredIDs) ?? []
    }
}

/// Local demo progress. The backend will replace the point heuristic with answer evaluation.
@MainActor @Observable
final class ReflectionJournal {
    private(set) var accounts: [String: ReflectionSnapshot] = [:]
    private(set) var latestAward: ReflectionAward?
    var errorMessage: String?
    @ObservationIgnored private let directory: URL
    private var consumedQuestionIDs: [String: Set<String>] = [:]

    init(directory: URL) {
        self.directory = directory
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file), let value = try? AppStore.decoder().decode(ReflectionSnapshot.self, from: data) {
                accounts[value.ownerID] = value
            }
        }
    }
    func snapshot(for ownerID: String) -> ReflectionSnapshot { accounts[ownerID] ?? ReflectionSnapshot(ownerID: ownerID) }
    /// A fresh launch offers eleven questions without resetting durable history.
    func availableQuestions(ownerID: String, recordedAnswerIDs: Set<String>) -> [ReflectionQuestion] {
        let progress = snapshot(for: ownerID)
        let answered = progress.answeredIDs.union(recordedAnswerIDs)
        let consumed = consumedQuestionIDs[ownerID] ?? []
        let unlocked = QuestionMasterLibrary.questions.filter {
            !consumed.contains($0.id) && ($0.followsQuestionID.map { answered.contains($0) } ?? true)
        }
        let fresh = unlocked.filter { !answered.contains($0.id) && !progress.rejectedIDs.contains($0.id) }
        let freshIDs = Set(fresh.map(\.id))
        let ordered = fresh.filter { $0.followsQuestionID != nil } + fresh.filter { $0.followsQuestionID == nil }
            + unlocked.filter { !freshIDs.contains($0.id) }
        return Array(ordered.prefix(max(0, 11 - consumed.count)))
    }
    func acknowledge(_ award: ReflectionAward) { if latestAward?.id == award.id { latestAward = nil } }
    func remember(ownerID: String, questionID: String) {
        var value = snapshot(for: ownerID)
        guard QuestionMasterLibrary.question(questionID) != nil, value.offeredIDs.insert(questionID).inserted else { return }
        _ = persist(value)
    }
    @discardableResult private func persist(_ value: ReflectionSnapshot) -> Bool {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            let key = value.ownerID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? UUID().uuidString
            try encoder.encode(value).write(to: directory.appending(path: key + ".json"), options: .atomic)
            accounts[value.ownerID] = value; errorMessage = nil; return true
        } catch { errorMessage = "Couldn't save question history. Try again."; return false }
    }
    @discardableResult
    func reject(ownerID: String, questionID: String) -> Bool {
        guard QuestionMasterLibrary.question(questionID) != nil else { return false }
        var value = snapshot(for: ownerID)
        value.rejectedIDs.insert(questionID)
        value.offeredIDs.insert(questionID)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            let key = ownerID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? UUID().uuidString
            try encoder.encode(value).write(to: directory.appending(path: key + ".json"), options: .atomic)
            accounts[ownerID] = value; errorMessage = nil
            consumedQuestionIDs[ownerID, default: []].insert(questionID)
            return true
        } catch { errorMessage = "Couldn't dismiss this question. Try again."; return false }
    }
    #if DEBUG && targetEnvironment(simulator)
    func resetPreview() {
        try? FileManager.default.removeItem(at: directory)
        accounts = [:]; latestAward = nil; errorMessage = nil
        consumedQuestionIDs = [:]
    }
    #endif

    static func demoMultiplier(duration: Double) -> Double {
        let seconds = duration.isFinite ? max(0, duration) : 0
        switch seconds {
        case 120...: return 2
        case 60...: return 1.8
        case 30...: return 1.6
        case 15...: return 1.4
        default: return 1.2
        }
    }

    @discardableResult
    func complete(ownerID: String, questionID: String? = nil, answerID: String, text: String? = nil, duration: Double = 0, qualityMultiplier: Double? = nil, qualityReason: String? = nil, countsForStreak: Bool = true) -> ReflectionAward? {
        var value = snapshot(for: ownerID)
        let question = questionID.flatMap { QuestionMasterLibrary.question($0) }
        guard (questionID == nil || question != nil), !value.awards.contains(where: { $0.id == answerID }) else { return nil }
        // Demo evaluation. A later answer assessor supplies a score in this same range.
        let base = questionID == nil ? 25 : 40
        let proposed = qualityMultiplier ?? Self.demoMultiplier(duration: duration)
        let multiplier = proposed.isFinite ? min(2, max(1.2, proposed)) : 1.2
        let points = Int((Double(base) * multiplier).rounded())
        let suppliedReason = qualityReason?.trimmingCharacters(in: .whitespacesAndNewlines)
        let reason: String
        if let suppliedReason, !suppliedReason.isEmpty { reason = String(suppliedReason.prefix(1200)) }
        else {
            reason = "Up to 2× for the quality, richness, depth and thoughtfulness of your answer. This demo uses recording length."
        }
        let now = Date()
        let dates = value.awards.filter { $0.streakEligible != false }.map(\.date)
        let previousStreak = ReflectionStreak.current(dates: dates, now: now)
        let currentStreak = ReflectionStreak.current(dates: dates + (countsForStreak ? [now] : []), now: now)
        let award = ReflectionAward(id: answerID, ownerID: ownerID, questionID: questionID,
            points: points, previousTotal: value.points, date: now, basePoints: base, multiplier: multiplier, streakCount: currentStreak.count, streakAdvanced: currentStreak.count > previousStreak.count, streakEligible: countsForStreak, multiplierReason: reason)
        if let text {
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, let questionID, let question else { return nil }
            value.textAnswers.append(ReflectionTextAnswer(id: answerID, questionID: questionID,
                questionText: question.text, text: clean, date: award.date))
        }
        value.awards.append(award)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            let key = ownerID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? UUID().uuidString
            try encoder.encode(value).write(to: directory.appending(path: key + ".json"), options: .atomic)
            accounts[ownerID] = value; latestAward = award; errorMessage = nil
            if let questionID { consumedQuestionIDs[ownerID, default: []].insert(questionID) }
            return award
        } catch { errorMessage = "Couldn't save reflection progress. Try again."; return nil }
    }
}

@MainActor extension AppStore {
    var availableReflectionQuestions: [ReflectionQuestion] {
        let recorded = QuestionMasterLibrary.answeredIDs(ownerID: me.id, photos: state.seed.photos, contexts: state.tribe.posts)
        return reflections.availableQuestions(ownerID: me.id, recordedAnswerIDs: recorded)
    }
}

enum OracleKnowledge {
    static func demo(for person: Person) -> String {
        OraclePortrait.summary(person.id)
    }
}
