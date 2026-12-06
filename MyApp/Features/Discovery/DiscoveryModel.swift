import Observation
import SwiftUI

enum DiscoveryScope: String, Codable, CaseIterable, Identifiable {
    case mutuals = "Mutuals", city = "My City", province = "My Province", anywhere = "Anywhere"
    var id: String { rawValue }
    static var locations: [Self] { [.city, .province, .anywhere] }
}

enum DiscoveryAgeRange: String, Codable, CaseIterable, Identifiable {
    case any = "Any age", eighteenToTwentyFour = "18–24", twentyFiveToThirtyFour = "25–34"
    case thirtyFiveToFortyFour = "35–44", fortyFivePlus = "45+"
    var id: String { rawValue }
    func contains(_ age: Int) -> Bool {
        switch self {
        case .any: age >= 18
        case .eighteenToTwentyFour: (18...24).contains(age)
        case .twentyFiveToThirtyFour: (25...34).contains(age)
        case .thirtyFiveToFortyFour: (35...44).contains(age)
        case .fortyFivePlus: age >= 45
        }
    }
}

enum DiscoveryGender: String, Codable, CaseIterable, Identifiable {
    case anyone = "Anyone", women = "Women", men = "Men", nonbinary = "Nonbinary"
    var id: String { rawValue }
}

enum DiscoveryDegree: String, Codable, CaseIterable, Identifiable {
    case friendsOfFriends = "Friends of friends", anyone = "Anyone"
    var id: String { rawValue }
}

struct DiscoveryPreferences: Codable, Equatable {
    var ageRange: DiscoveryAgeRange = .any
    var gender: DiscoveryGender = .anyone
    init(ageRange: DiscoveryAgeRange = .any, gender: DiscoveryGender = .anyone) {
        self.ageRange = ageRange; self.gender = gender
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        ageRange = (try? values.decode(DiscoveryAgeRange.self, forKey: .ageRange)) ?? .any
        gender = (try? values.decode(DiscoveryGender.self, forKey: .gender)) ?? .anyone
    }
}

struct DiscoveryOptions: Codable, Equatable {
    var degree: DiscoveryDegree = .friendsOfFriends
    var location: DiscoveryScope = .city
    var preferences = DiscoveryPreferences()
    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        degree = (try? values.decode(DiscoveryDegree.self, forKey: .degree)) ?? .friendsOfFriends
        location = (try? values.decode(DiscoveryScope.self, forKey: .location)) ?? .city
        preferences = (try? values.decode(DiscoveryPreferences.self, forKey: .preferences)) ?? .init()
    }
}

enum DiscoveryDisposition: String, Codable { case pending, declined, revoked }

struct DiscoveryEntry: Codable, Identifiable, Equatable {
    let id: String
    let seed: Int
    let initiatedByMe: Bool
    var approvedByMe: Bool
    var approvedByThem: Bool
    var revealed = false
    var scope: DiscoveryScope = .mutuals
    var detail = ""
    var preferences = DiscoveryPreferences()
    var candidateID: String?
    var disposition: DiscoveryDisposition = .pending
    var viewings = 0
    var isReady: Bool { approvedByMe && approvedByThem && disposition == .pending }

    init(id: String, seed: Int, initiatedByMe: Bool, approvedByMe: Bool, approvedByThem: Bool,
         revealed: Bool = false, scope: DiscoveryScope = .mutuals, detail: String = "",
         preferences: DiscoveryPreferences = .init(), candidateID: String? = nil) {
        self.id = id; self.seed = seed; self.initiatedByMe = initiatedByMe
        self.approvedByMe = approvedByMe; self.approvedByThem = approvedByThem
        self.revealed = revealed; self.scope = scope; self.detail = detail
        self.preferences = preferences; self.candidateID = candidateID
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        seed = (try? values.decode(Int.self, forKey: .seed)) ?? 0
        initiatedByMe = (try? values.decode(Bool.self, forKey: .initiatedByMe)) ?? true
        approvedByMe = (try? values.decode(Bool.self, forKey: .approvedByMe)) ?? false
        approvedByThem = (try? values.decode(Bool.self, forKey: .approvedByThem)) ?? false
        revealed = (try? values.decode(Bool.self, forKey: .revealed)) ?? false
        scope = (try? values.decode(DiscoveryScope.self, forKey: .scope)) ?? .mutuals
        detail = (try? values.decode(String.self, forKey: .detail)) ?? ""
        preferences = (try? values.decode(DiscoveryPreferences.self, forKey: .preferences)) ?? .init()
        candidateID = try? values.decode(String.self, forKey: .candidateID)
        disposition = (try? values.decode(DiscoveryDisposition.self, forKey: .disposition)) ?? .pending
        viewings = max(0, (try? values.decode(Int.self, forKey: .viewings)) ?? 0)
    }

    var story: String {
        TorontoAdventure.summary(for: TorontoAdventure.personID(seed: seed))
    }
}

struct DiscoveryCandidate: Identifiable, Hashable {
    let seed: Int
    var batchID: String? = nil
    var id: String { batchID.map { "candidate-\($0)-\(seed)" } ?? "candidate-\(seed)" }
    var age: Int { 18 + (seed * 7) % 43 }
    var gender: DiscoveryGender { [.women, .men, .nonbinary][(seed / 2) % 3] }
    var isFriendOfFriend: Bool { seed % 2 == 0 }
    var location: DiscoveryScope { [.city, .province, .anywhere][(seed / 3) % 3] }
    var story: String {
        DiscoveryEntry(id: id, seed: seed, initiatedByMe: true, approvedByMe: false, approvedByThem: false).story
    }
}

enum OracleStage: String, Codable { case compose, review, thinking, results }

enum OracleContext: String, Codable, CaseIterable, Identifiable {
    case anything = "Anything", plans = "Make plans", interests = "Shared interests"
    var id: String { rawValue }
    var symbol: String {
        switch self { case .anything: "sparkles"; case .plans: "sun.max"; case .interests: "leaf" }
    }
}

enum OracleQueryCleaner {
    /// Deliberately conservative demo cleanup: no facts or search intent are invented.
    static func clean(_ text: String) -> String {
        let whitespace = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = whitespace.replacingOccurrences(of: "^(?:(?:um|uh|erm)[, .]+)+", with: "",
            options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "" }
        return String(first).uppercased() + String(trimmed.dropFirst())
    }
}

/// A separate local sidecar keeps discovery decisions out of AppStore's journal
/// schema. Demo candidates and replies never imply a remote search or consent.
@MainActor @Observable
final class DiscoveryModel {
    var entries: [DiscoveryEntry] { didSet { save() } }
    var options = DiscoveryOptions() { didSet { save() } }
    var prompt = "" { didSet { save() } }
    var oracleStage: OracleStage = .compose { didSet { save() } }
    var oracleContext: OracleContext = .anything { didSet { save() } }
    var oracleTranscript = "" { didSet { save() } }
    private(set) var oracleSubmittedQuery = "" { didSet { save() } }
    private(set) var oracleCandidateSeeds: [Int] = [] { didSet { save() } }
    private(set) var passedCandidateIDs: Set<String> = [] { didSet { save() } }
    private(set) var notifiedMatchIDs: Set<String> = [] { didSet { save() } }
    @ObservationIgnored var pendingVoice: OracleVoiceInput?
    var voiceSearchError: String?
    private(set) var persistenceError: String?
    private var demoSeedVersion = 0
    private var searchBatchID: String?
    private var searchSeedOffset = 0
    private let demoMode: Bool
    @ObservationIgnored private let persistenceURL: URL?
    @ObservationIgnored private var loading = true

    static var defaultPersistenceURL: URL {
        URL.applicationSupportDirectory.appending(path: "Retro", directoryHint: .isDirectory)
            .appending(path: "discovery-v1.json")
    }

    static func persistenceURL(for accountID: String) -> URL {
        if accountID == "evan" { return defaultPersistenceURL }
        let key = accountID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? accountID
        return defaultPersistenceURL.deletingLastPathComponent().appending(path: "discovery-\(key).json")
    }

    nonisolated static var seedEntries: [DiscoveryEntry] {
        (0..<8).map { index in
            let outgoing = index < 4
            let ready = index == 0 || index == 1 || index == 4
            return DiscoveryEntry(id: "demo-\(index)", seed: index, initiatedByMe: outgoing,
                                  approvedByMe: outgoing || ready, approvedByThem: !outgoing || ready)
        }
    }

    init(persistenceURL: URL? = nil, resetsWithDemo: Bool = false, demoMode: Bool = false) {
        self.persistenceURL = persistenceURL
        self.demoMode = demoMode
        entries = Self.seedEntries
        if let persistenceURL, !(resetsWithDemo && ProcessInfo.processInfo.arguments.contains("--reset-demo")),
           let data = try? Data(contentsOf: persistenceURL), let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) {
            entries = snapshot.entries
            options = snapshot.options
            prompt = snapshot.prompt
            passedCandidateIDs = snapshot.passed
            notifiedMatchIDs = snapshot.notified
            demoSeedVersion = snapshot.demoSeedVersion
            searchBatchID = snapshot.searchBatchID
            searchSeedOffset = snapshot.searchSeedOffset
            oracleStage = snapshot.oracleStage == .thinking ? .review : snapshot.oracleStage
            oracleContext = snapshot.oracleContext
            oracleTranscript = snapshot.oracleTranscript
            oracleSubmittedQuery = snapshot.oracleSubmittedQuery
            oracleCandidateSeeds = snapshot.oracleCandidateSeeds
        }
        let needsDemoSeed = demoSeedVersion < 1
        if needsDemoSeed {
            // Add new offers once; never reset a consumed or revoked request.
            for outgoing in [true, false] {
                let missing = max(0, 4 - visibleOffers(outgoing: outgoing).count)
                for index in 0..<missing {
                    let ready = index == 0
                    entries.append(DiscoveryEntry(id: "demo-refill-\(UUID().uuidString)",
                        seed: 8 + index + (outgoing ? 0 : 4), initiatedByMe: outgoing,
                        approvedByMe: outgoing || ready, approvedByThem: !outgoing || ready))
                }
            }
            demoSeedVersion = 1
        }
        loading = false
        if needsDemoSeed || (resetsWithDemo && ProcessInfo.processInfo.arguments.contains("--reset-demo")) { save() }
    }

    func entry(_ id: String) -> DiscoveryEntry? { entries.first { $0.id == id } }
    private func visibleOffers(outgoing: Bool) -> [DiscoveryEntry] {
        entries.filter { $0.initiatedByMe == outgoing && $0.disposition == .pending && (!$0.revealed || $0.viewings < 2) }
            .sorted { $0.id < $1.id }
    }
    func pending(outgoing: Bool) -> [DiscoveryEntry] {
        visibleOffers(outgoing: outgoing).filter { !$0.isReady }
    }
    var readyEntries: [DiscoveryEntry] {
        entries.filter { $0.isReady && !$0.revealed }.sorted { $0.id < $1.id }
    }
    /// Both directions of a mutual match live in Found You, alongside inbound requests.
    var foundEntries: [DiscoveryEntry] { entries.filter { $0.disposition == .pending && !$0.revealed && (!$0.initiatedByMe || $0.isReady) }.sorted { $0.id < $1.id } }

    /// Refill only between browsing sessions, so a scrolling list stays stable.
    /// Every offer is new; existing decisions and revealed people stay untouched.
    @discardableResult
    func replenishDemoConnections() -> Bool {
        guard demoMode else { return true }
        let readyMissing = max(0, 3 - readyEntries.count)
        let incomingMissing = max(0, 5 - pending(outgoing: false).count)
        let outgoingMissing = max(0, 3 - pending(outgoing: true).count)
        guard readyMissing + incomingMissing + outgoingMissing > 0 else { return true }
        let offset = (entries.count % 774) * 7 % 774
        let seeds = (0..<774).map { DiscoveryCandidate(seed: 12 + (offset + $0) % 774) }
            .filter { matchesOptions($0) }.map(\.seed)
        guard !seeds.isEmpty else { return true }
        let previous = entries
        var updated = entries
        for index in 0..<(readyMissing + incomingMissing + outgoingMissing) {
            let ready = index < readyMissing
            let outgoing = index >= readyMissing + incomingMissing
            updated.append(DiscoveryEntry(id: "demo-auto-\(UUID().uuidString)", seed: seeds[index % seeds.count],
                initiatedByMe: outgoing, approvedByMe: outgoing || ready, approvedByThem: !outgoing || ready,
                scope: options.location, preferences: options.preferences))
        }
        entries = updated
        guard persistenceError == nil else {
            loading = true; entries = previous; loading = false
            return false
        }
        return true
    }

    private func matchesOptions(_ candidate: DiscoveryCandidate) -> Bool {
        let degree = options.degree == .anyone || candidate.isFriendOfFriend
        let location = options.location == .anywhere || options.location == .mutuals
            || candidate.location == .city || (options.location == .province && candidate.location == .province)
        return degree && location && options.preferences.ageRange.contains(candidate.age)
            && (options.preferences.gender == .anyone || options.preferences.gender == candidate.gender)
    }

    var availableCandidates: [DiscoveryCandidate] {
        // 774 seeds cover a complete demographic/location cycle. Cap each
        // batch so even narrow Filters have results without a huge drawer.
        let excluded = passedCandidateIDs.union(entries.compactMap(\.candidateID))
        let offset = searchSeedOffset, batchID = searchBatchID
        return Array((0..<774).lazy.map { DiscoveryCandidate(seed: $0 + 12 + offset, batchID: batchID) }.filter { candidate in
            guard !excluded.contains(candidate.id) else { return false }
            return self.matchesOptions(candidate)
        }.prefix(12))
    }
    var readyIDs: [String] { readyEntries.map(\.id) }

    func beginSearch() {
        if searchBatchID != nil { searchSeedOffset = (searchSeedOffset + 18) % 774 }
        // Reused demo characters are new offers, with independent decisions.
        searchBatchID = UUID().uuidString
        save()
    }

    var oracleResults: [DiscoveryCandidate] {
        let excluded = passedCandidateIDs.union(entries.compactMap(\.candidateID))
        return oracleCandidateSeeds.map { DiscoveryCandidate(seed: $0, batchID: searchBatchID) }
            .filter { !excluded.contains($0.id) }
    }

    func beginSpokenSearch(_ voice: OracleVoiceInput) {
        pendingVoice?.cancel()
        pendingVoice = voice; voiceSearchError = nil
        prompt = ""; oracleTranscript = ""
        oracleStage = .thinking
    }
    func finishSpokenSearch() async -> Bool {
        guard let voice = pendingVoice else { return false }
        let transcript = await voice.finish()
        guard pendingVoice === voice, !Task.isCancelled else { return false }
        pendingVoice = nil
        guard let transcript, !transcript.isEmpty else {
            voiceSearchError = voice.error ?? "Try recording again, or type your search."
            oracleStage = .compose
            return false
        }
        oracleTranscript = transcript; prompt = transcript
        return submitOracleQuery()
    }
    func cancelSpokenSearch() {
        pendingVoice?.cancel(); pendingVoice = nil
        if oracleStage == .thinking { oracleStage = prompt.isEmpty ? .compose : .review }
    }

    func reviewOracleQuery() {
        prompt = OracleQueryCleaner.clean(prompt)
        guard !prompt.isEmpty else { return }
        oracleStage = .review
    }

    @discardableResult
    func submitOracleQuery() -> Bool {
        let query = OracleQueryCleaner.clean(prompt)
        guard !query.isEmpty else { return false }
        let oldBatch = searchBatchID, oldOffset = searchSeedOffset
        let oldSeeds = oracleCandidateSeeds, oldQuery = oracleSubmittedQuery
        loading = true
        prompt = query
        beginSearch()
        oracleSubmittedQuery = query
        oracleCandidateSeeds = availableCandidates.map(\.seed)
        oracleStage = .thinking
        loading = false
        save()
        guard persistenceError == nil else {
            loading = true
            searchBatchID = oldBatch; searchSeedOffset = oldOffset
            oracleCandidateSeeds = oldSeeds; oracleSubmittedQuery = oldQuery
            oracleStage = .review
            loading = false
            return false
        }
        return true
    }

    func finishOracleSearch() {
        guard oracleStage == .thinking else { return }
        oracleStage = .results
    }

    func newOracleQuery() {
        oracleStage = .compose
        oracleTranscript = ""
        // Retain the last query as an editable starting point. Sending creates a fresh batch.
    }

    func prepareOracleForOpening() {
        if oracleStage == .results && oracleResults.isEmpty { newOracleQuery() }
    }

    @discardableResult
    func discover(scope: DiscoveryScope, detail: String, preferences: DiscoveryPreferences = .init()) -> String {
        let id = UUID().uuidString
        entries.append(DiscoveryEntry(id: id, seed: entries.count, initiatedByMe: true, approvedByMe: true,
                                     approvedByThem: false, scope: scope, detail: detail, preferences: preferences))
        return id
    }
    @discardableResult
    func reachOut(to candidate: DiscoveryCandidate) -> String? {
        guard !passedCandidateIDs.contains(candidate.id), !entries.contains(where: { $0.candidateID == candidate.id }) else { return nil }
        let id = UUID().uuidString
        let previous = entries
        // Local demo reciprocity only. A future live caller gets no simulated consent.
        let demoReciprocity = demoMode && !candidate.seed.isMultiple(of: 5)
        entries.append(DiscoveryEntry(id: id, seed: candidate.seed, initiatedByMe: true,
                                     approvedByMe: true, approvedByThem: demoReciprocity, scope: options.location,
                                     detail: oracleStage == .results ? oracleSubmittedQuery : prompt,
                                     preferences: options.preferences, candidateID: candidate.id))
        guard persistenceError == nil else {
            loading = true; entries = previous; loading = false
            return nil
        }
        return id
    }
    @discardableResult
    func pass(_ candidate: DiscoveryCandidate) -> Bool {
        let previous = passedCandidateIDs
        passedCandidateIDs.insert(candidate.id)
        guard persistenceError == nil else {
            loading = true; passedCandidateIDs = previous; loading = false
            return false
        }
        return true
    }
    func approve(_ id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }), !entries[index].initiatedByMe,
              entries[index].disposition == .pending else { return }
        entries[index].approvedByMe = true
    }
    func decline(_ id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }),
              !entries[index].revealed, entries[index].disposition == .pending else { return }
        entries[index].disposition = .declined
    }
    func revoke(_ id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].initiatedByMe,
              !entries[index].isReady else { return }
        entries[index].disposition = .revoked
    }
    func reveal(_ id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].isReady else { return }
        if !entries[index].revealed {
            entries[index].revealed = true
            entries[index].viewings = 1
        }
    }
    func recordViewing(_ id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].revealed else { return }
        entries[index].viewings += 1
    }
    func claimNewReadyMatch() -> DiscoveryEntry? {
        guard let match = entries.first(where: { $0.isReady && !$0.revealed && !notifiedMatchIDs.contains($0.id) }) else { return nil }
        notifiedMatchIDs.insert(match.id)
        return match
    }
    func claimNewDiscoveryNotice() -> DiscoveryEntry? {
        guard let entry = foundEntries.first(where: { !$0.revealed && !notifiedMatchIDs.contains($0.id)
            && !notifiedMatchIDs.contains(noticeKey($0)) }) else { return nil }
        notifiedMatchIDs.insert(noticeKey(entry))
        return entry
    }
    func claimNewDiscoveryNotices() -> [DiscoveryEntry] {
        let fresh = foundEntries.filter { !notifiedMatchIDs.contains($0.id) && !notifiedMatchIDs.contains(noticeKey($0)) }
        notifiedMatchIDs.formUnion(fresh.map { noticeKey($0) })
        return fresh
    }
    var unreadDiscoveryCount: Int {
        foundEntries.filter { !$0.revealed && !notifiedMatchIDs.contains($0.id) && !notifiedMatchIDs.contains(noticeKey($0)) }.count
    }
    private func noticeKey(_ entry: DiscoveryEntry) -> String { "\(entry.isReady ? "ready" : "incoming")-\(entry.id)" }

    private struct Snapshot: Codable {
        var version = 1
        var entries: [DiscoveryEntry]
        var options: DiscoveryOptions
        var prompt: String
        var passed: Set<String>
        var notified: Set<String>
        var demoSeedVersion: Int
        var searchBatchID: String?
        var searchSeedOffset: Int
        var oracleStage: OracleStage
        var oracleContext: OracleContext
        var oracleTranscript: String
        var oracleSubmittedQuery: String
        var oracleCandidateSeeds: [Int]
        @MainActor init(model: DiscoveryModel) {
            entries = model.entries; options = model.options; prompt = model.prompt
            passed = model.passedCandidateIDs; notified = model.notifiedMatchIDs
            demoSeedVersion = model.demoSeedVersion
            searchBatchID = model.searchBatchID; searchSeedOffset = model.searchSeedOffset
            oracleStage = model.oracleStage; oracleContext = model.oracleContext
            oracleTranscript = model.oracleTranscript; oracleSubmittedQuery = model.oracleSubmittedQuery
            oracleCandidateSeeds = model.oracleCandidateSeeds
        }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            entries = (try? values.decode([DiscoveryEntry].self, forKey: .entries)) ?? DiscoveryModel.seedEntries
            options = (try? values.decode(DiscoveryOptions.self, forKey: .options)) ?? .init()
            prompt = (try? values.decode(String.self, forKey: .prompt)) ?? ""
            passed = (try? values.decode(Set<String>.self, forKey: .passed)) ?? []
            notified = (try? values.decode(Set<String>.self, forKey: .notified)) ?? []
            demoSeedVersion = (try? values.decode(Int.self, forKey: .demoSeedVersion)) ?? 0
            searchBatchID = try? values.decode(String.self, forKey: .searchBatchID)
            searchSeedOffset = max(0, (try? values.decode(Int.self, forKey: .searchSeedOffset)) ?? 0) % 774
            oracleStage = (try? values.decode(OracleStage.self, forKey: .oracleStage)) ?? .compose
            oracleContext = (try? values.decode(OracleContext.self, forKey: .oracleContext)) ?? .anything
            oracleTranscript = (try? values.decode(String.self, forKey: .oracleTranscript)) ?? ""
            oracleSubmittedQuery = (try? values.decode(String.self, forKey: .oracleSubmittedQuery)) ?? ""
            oracleCandidateSeeds = Array(((try? values.decode([Int].self, forKey: .oracleCandidateSeeds)) ?? [])
                .filter { $0 >= 0 }.prefix(12))
        }
    }
    private func save() {
        guard !loading, let persistenceURL else { return }
        do {
            try FileManager.default.createDirectory(at: persistenceURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Snapshot(model: self))
            try data.write(to: persistenceURL, options: .atomic)
            persistenceError = nil
        } catch { persistenceError = "Couldn't save discovery changes." }
    }
}

enum DiscoveryStyle {
    static let forest = Color(red: 0.08, green: 0.24, blue: 0.16)
    static let mint = Color(red: 0.57, green: 0.79, blue: 0.61)
    static let ink = Color(red: 0.07, green: 0.12, blue: 0.09)
    static let paper = Color(red: 0.97, green: 0.97, blue: 0.96)
    static let green = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.57, green: 0.79, blue: 0.61, alpha: 1)
            : UIColor(red: 0.12, green: 0.34, blue: 0.23, alpha: 1)
    })
}

struct DiscoveryEyebrow: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10, weight: .semibold))
            .tracking(2).foregroundStyle(.secondary)
    }
}

struct SpudPortrait: View {
    var size: CGFloat = 66
    var body: some View {
        Group {
            if let image = MediaLibrary.shared.image(for: "Discovery/spud.png") {
                Image(uiImage: image).resizable().scaledToFit()
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct SpudNote: View {
    let text: String
    var showsTitle = false
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            SpudPortrait()
            VStack(alignment: .leading, spacing: 5) {
                if showsTitle { DiscoveryEyebrow(text: "A little nudge from Spud") }
                Text(text).font(.system(size: 13)).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityElement(children: .combine)
    }
}

struct DiscoveryPrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity).frame(minHeight: 52)
            .foregroundStyle(DiscoveryStyle.paper)
            .background(DiscoveryStyle.forest, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}
