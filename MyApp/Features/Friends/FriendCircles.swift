import Foundation
import Observation

enum TribeKind: String, Codable, CaseIterable { case main, group }

struct FriendCircle: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var memberIDs: [String]
    var kind: TribeKind = .main
    /// Closeness remains stable when the user arranges the list visually.
    var hierarchyRank: Int = 0

    init(id: String, name: String, memberIDs: [String] = [], kind: TribeKind = .main, hierarchyRank: Int = 0) {
        self.id = id; self.name = name; self.memberIDs = memberIDs
        self.kind = kind; self.hierarchyRank = hierarchyRank
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Circle"
        memberIDs = try c.decodeIfPresent([String].self, forKey: .memberIDs) ?? []
        kind = (try? c.decode(TribeKind.self, forKey: .kind)) ?? .main
        hierarchyRank = (try? c.decode(Int.self, forKey: .hierarchyRank)) ?? -1
    }
}

/// Keep the historical path so rebranding never creates an empty membership store.
/// A person has one main level and may belong to any number of independent groups.
@MainActor @Observable
final class FriendCircles {
    private(set) var circles: [FriendCircle]
    private(set) var persistenceError: String?
    @ObservationIgnored private let persistenceURL: URL?
    @ObservationIgnored private var unreadableSnapshot = false
    nonisolated static let samplePrefix = "sample-animal-"
    nonisolated static let sampleCount = 36
    static var defaultPersistenceURL: URL {
        URL.applicationSupportDirectory.appending(path: "Retro", directoryHint: .isDirectory)
            .appending(path: "circles-v1.json")
    }

    var mainTribes: [FriendCircle] { circles.filter { $0.kind == .main }.sorted { $0.hierarchyRank < $1.hierarchyRank } }
    var groups: [FriendCircle] { circles.filter { $0.kind == .group } }

    init(persistenceURL: URL? = nil) {
        self.persistenceURL = persistenceURL
        circles = Self.initialCircles
        var reset = false
        #if DEBUG
        reset = ProcessInfo.processInfo.arguments.contains("--reset-demo")
        #endif
        guard !reset, let persistenceURL, FileManager.default.fileExists(atPath: persistenceURL.path) else { return }
        do {
            let decoded = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: persistenceURL))
            var unique: [FriendCircle] = []
            var mainMembers = Set<String>()
            for (index, circle) in decoded.circles.enumerated() {
                if let existing = unique.firstIndex(where: { $0.id == circle.id }) {
                    for member in circle.memberIDs where !unique[existing].memberIDs.contains(member) {
                        if unique[existing].kind == .group || mainMembers.insert(member).inserted {
                            unique[existing].memberIDs.append(member)
                        }
                    }
                    continue
                }
                var value = circle
                if value.hierarchyRank < 0 { value.hierarchyRank = index }
                var localMembers = Set<String>()
                value.memberIDs = value.memberIDs.filter {
                    localMembers.insert($0).inserted && (value.kind == .group || mainMembers.insert($0).inserted)
                }
                if value.name == "Circle \(index + 1)", index < 3 { value.name = ["Day Ones", "Friends", "Buddies"][index] }
                unique.append(value)
            }
            circles = unique
        } catch {
            unreadableSnapshot = true
            persistenceError = "Your saved tribes couldn't be read. The original file is preserved."
        }
    }

    nonisolated static var initialCircles: [FriendCircle] {
        (0..<3).map { index in
            FriendCircle(id: "circle-\(index + 1)", name: ["Day Ones", "Friends", "Buddies"][index],
                memberIDs: (index * 12..<(index + 1) * 12).map { "sample-animal-\($0)" }, hierarchyRank: index)
        }
    }

    func reconcile(friendIDs: [String]) {
        let known = Set(mainTribes.flatMap(\.memberIDs))
        var seen = known
        let additions = friendIDs.filter { seen.insert($0).inserted }
        guard !additions.isEmpty else { return }
        var candidate = circles
        if !candidate.contains(where: { $0.kind == .main }) {
            candidate.insert(FriendCircle(id: UUID().uuidString, name: "Buddies", hierarchyRank: 2), at: 0)
        }
        let mainIndices = candidate.indices.filter { candidate[$0].kind == .main }.sorted {
            candidate[$0].hierarchyRank < candidate[$1].hierarchyRank
        }
        guard !mainIndices.isEmpty else { return }
        // Only newly encountered people are assigned. Never rebalance an
        // existing user's memberships when the bundled catalog gains people.
        let sampleLevels = ["brett": 0, "justin": 1, "liam": 2, "matt": 0, "sophie": 1, "talia": 2]
        for memberID in additions {
            let level = min(mainIndices.count - 1, sampleLevels[memberID] ?? (mainIndices.count - 1))
            candidate[mainIndices[level]].memberIDs.append(memberID)
        }
        _ = commit(candidate)
    }

    @discardableResult
    func create(name: String, kind: TribeKind = .main) -> String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let id = UUID().uuidString
        var candidate = circles
        candidate.append(FriendCircle(id: id, name: String(clean.prefix(60)), kind: kind,
            hierarchyRank: (mainTribes.map(\.hierarchyRank).max() ?? -1) + 1))
        return commit(candidate) ? id : nil
    }

    @discardableResult
    func rename(_ circleID: String, to name: String) -> Bool {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = circles.firstIndex(where: { $0.id == circleID }) else { return false }
        var candidate = circles
        candidate[index].name = String(clean.prefix(60))
        return commit(candidate)
    }

    @discardableResult
    func move(_ memberID: String, to circleID: String) -> Bool {
        guard let destination = circles.firstIndex(where: { $0.id == circleID }),
              circles.contains(where: { $0.memberIDs.contains(memberID) }) else { return false }
        if circles[destination].kind == .group {
            return setGroupMembership(memberID, groupID: circleID, included: true)
        }
        guard !circles[destination].memberIDs.contains(memberID) else { return false }
        var candidate = circles
        for index in candidate.indices where candidate[index].kind == .main {
            candidate[index].memberIDs.removeAll { $0 == memberID }
        }
        candidate[destination].memberIDs.append(memberID)
        return commit(candidate)
    }

    @discardableResult
    func setGroupMembership(_ memberID: String, groupID: String, included: Bool) -> Bool {
        guard let index = circles.firstIndex(where: { $0.id == groupID && $0.kind == .group }),
              circles.contains(where: { $0.memberIDs.contains(memberID) }),
              circles[index].memberIDs.contains(memberID) != included else { return false }
        var candidate = circles
        if included { candidate[index].memberIDs.append(memberID) }
        else { candidate[index].memberIDs.removeAll { $0 == memberID } }
        return commit(candidate)
    }

    func mainTier(for memberID: String) -> FriendCircle? { mainTribes.first { $0.memberIDs.contains(memberID) } }

    func resolvedAudience(mainTierID: String?, groupIDs: Set<String>) -> PublicationAudience {
        var recipients = Set<String>()
        let boundary = mainTierID.flatMap { id in mainTribes.first { $0.id == id } }
        if let boundary {
            recipients.formUnion(mainTribes.filter { $0.hierarchyRank <= boundary.hierarchyRank }.flatMap(\.memberIDs))
        }
        let selectedGroups = groups.filter { groupIDs.contains($0.id) }
        recipients.formUnion(selectedGroups.flatMap(\.memberIDs))
        return PublicationAudience(mainTierID: boundary?.id, groupIDs: Set(selectedGroups.map(\.id)), recipientIDs: recipients)
    }

    @discardableResult
    func deleteIfEmpty(_ circleID: String) -> Bool {
        guard let circle = circles.first(where: { $0.id == circleID }), circle.memberIDs.isEmpty else { return false }
        return commit(circles.filter { $0.id != circleID })
    }

    @discardableResult
    func reorder(_ circleID: String, by offset: Int) -> Bool {
        guard let source = circles.firstIndex(where: { $0.id == circleID }) else { return false }
        let destination = min(circles.count - 1, max(0, source + offset))
        guard source != destination else { return false }
        var candidate = circles
        let item = candidate.remove(at: source); candidate.insert(item, at: destination)
        return commit(candidate)
    }

    nonisolated static func sampleSeed(_ id: String) -> Int? {
        guard id.hasPrefix(samplePrefix), let seed = Int(id.dropFirst(samplePrefix.count)), (0..<sampleCount).contains(seed) else { return nil }
        return seed
    }

    private func commit(_ candidate: [FriendCircle]) -> Bool {
        guard !unreadableSnapshot else { return false }
        if let persistenceURL {
            do {
                try FileManager.default.createDirectory(at: persistenceURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(Snapshot(version: 2, circles: candidate)).write(to: persistenceURL, options: .atomic)
            } catch {
                persistenceError = "Couldn't save your tribes. Your change hasn't been applied."
                return false
            }
        }
        circles = candidate; persistenceError = nil
        return true
    }

    private struct Snapshot: Codable { var version: Int?; var circles: [FriendCircle] }
}
