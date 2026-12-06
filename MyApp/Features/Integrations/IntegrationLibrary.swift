import CryptoKit
import Foundation
import Observation

/// Import versions are committed by an atomic index switch. Failed imports never
/// overwrite the current version. Raw exports remain local for later indexing.
@MainActor @Observable final class IntegrationLibrary {
    private(set) var accounts: [String: [IntegrationConnection]] = [:]
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private var importing: Set<String> = []
    init(directory: URL) {
        self.directory = directory
        if let data = try? Data(contentsOf: directory.appending(path: "index.json")),
           let saved = try? AppStore.decoder().decode([String: [IntegrationConnection]].self, from: data) { accounts = saved }
    }
    func connections(ownerID: String) -> [IntegrationConnection] { accounts[ownerID] ?? [] }
    func connection(_ provider: IntegrationProvider, ownerID: String) -> IntegrationConnection? { connections(ownerID: ownerID).first { $0.provider == provider } }
    private func folder(_ provider: IntegrationProvider, ownerID: String) -> URL {
        directory.appending(path: Self.digest(ownerID)).appending(path: provider.rawValue)
    }
    nonisolated static func digest(_ string: String) -> String { SHA256.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined() }
    nonisolated static func protectedWrite(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        var value = url; var attributes = URLResourceValues(); attributes.isExcludedFromBackup = true
        try value.setResourceValues(attributes)
    }
    private func persist(_ next: [String: [IntegrationConnection]]) throws {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        try Self.protectedWrite(encoder.encode(next), to: directory.appending(path: "index.json"))
        accounts = next
    }
    func setEnabled(_ enabled: Bool, provider: IntegrationProvider, ownerID: String) throws {
        var next = accounts
        guard let index = next[ownerID]?.firstIndex(where: { $0.provider == provider }) else { return }
        next[ownerID]?[index].enabled = enabled
        try persist(next)
    }
    func items(provider: IntegrationProvider, ownerID: String) async -> [IntegrationItem] {
        guard let connection = connection(provider, ownerID: ownerID) else { return [] }
        let url = folder(provider, ownerID: ownerID).appending(path: connection.version).appending(path: "items.json")
        return await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url) else { return [] }
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            return (try? decoder.decode([IntegrationItem].self, from: data)) ?? []
        }.value
    }
    func importFiles(_ urls: [URL], provider: IntegrationProvider, ownerID: String) async throws {
        try await commit(provider: provider, ownerID: ownerID, demo: false) { staging in
            try await Task.detached(priority: .userInitiated) { try IntegrationFileParser.prepare(urls, provider: provider, staging: staging) }.value
        }
    }
    func importItems(_ items: [IntegrationItem], provider: IntegrationProvider, ownerID: String, demo: Bool = false) async throws {
        try await commit(provider: provider, ownerID: ownerID, demo: demo) { staging in
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            try Self.protectedWrite(encoder.encode(items), to: staging.appending(path: "raw/snapshot.json"))
            return IntegrationPreparedImport(items: items, fileCount: 1, limited: false)
        }
    }
    private func commit(provider: IntegrationProvider, ownerID: String, demo: Bool,
                        prepare: (URL) async throws -> IntegrationPreparedImport) async throws {
        let key = ownerID + ":" + provider.rawValue
        guard importing.insert(key).inserted else { throw IntegrationImportError.message("An import is already in progress.") }
        defer { importing.remove(key) }
        let parent = folder(provider, ownerID: ownerID), version = UUID().uuidString
        let staging = parent.appending(path: ".staging-" + version), destination = parent.appending(path: version)
        var committed = false
        defer {
            try? FileManager.default.removeItem(at: staging)
            if !committed { try? FileManager.default.removeItem(at: destination) }
        }
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        var root = directory; var attributes = URLResourceValues(); attributes.isExcludedFromBackup = true
        try root.setResourceValues(attributes)
        let prepared = try await prepare(staging)
        let previous = connection(provider, ownerID: ownerID)
        guard !(demo && previous?.demo == false) else { throw IntegrationImportError.message("Your imported data is already here.") }
        let old = previous?.demo == false && !demo ? await items(provider: provider, ownerID: ownerID) : []
        if previous?.demo == false && (previous?.itemCount ?? 0) > 0 && old.isEmpty {
            throw IntegrationImportError.message("The previous import could not be read. Your saved export is still on this iPhone.")
        }
        var combined = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { _, newer in newer })
        for item in prepared.items { combined[item.id] = item }
        let ordered = combined.values.sorted {
            if $0.date != $1.date { return ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            return $0.title == $1.title ? $0.id < $1.id : $0.title < $1.title
        }
        let records = Array(ordered.prefix(6000))
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        try Self.protectedWrite(encoder.encode(records), to: staging.appending(path: "items.json"))
        try FileManager.default.moveItem(at: staging, to: destination)
        let current = IntegrationConnection(provider: provider, version: version, importedAt: Date(), itemCount: records.count,
            fileCount: (previous?.demo == false && !demo ? previous?.fileCount ?? 0 : 0) + prepared.fileCount,
            demo: demo, enabled: demo ? false : (previous?.demo == false ? previous?.enabled ?? true : true),
            limited: prepared.limited || ordered.count > records.count || (previous?.limited ?? false), samples: Array(records.prefix(2)).map {
                IntegrationItem(id: $0.id, title: String($0.title.prefix(100)), text: String($0.text.prefix(650)), source: $0.source, date: $0.date)
            })
        var next = accounts; next[ownerID, default: []].removeAll { $0.provider == provider }; next[ownerID, default: []].append(current)
        try persist(next); committed = true
    }
    func remove(_ provider: IntegrationProvider, ownerID: String) throws {
        guard !importing.contains(ownerID + ":" + provider.rawValue) else { throw IntegrationImportError.message("Wait for this import to finish.") }
        let source = folder(provider, ownerID: ownerID)
        let tombstone = directory.appending(path: "removed-" + UUID().uuidString)
        let exists = FileManager.default.fileExists(atPath: source.path)
        if exists { try FileManager.default.moveItem(at: source, to: tombstone) }
        do {
            var next = accounts; next[ownerID]?.removeAll { $0.provider == provider }; try persist(next)
        } catch {
            if exists { try? FileManager.default.moveItem(at: tombstone, to: source) }; throw error
        }
        if exists { try FileManager.default.removeItem(at: tombstone) }
    }
    #if DEBUG && targetEnvironment(simulator)
    func resetPreview() {
        try? FileManager.default.removeItem(at: directory)
        accounts = [:]
    }
    #endif
    func callContext(ownerID: String) -> [IntegrationItem] {
        connections(ownerID: ownerID).filter { $0.enabled && !$0.demo }.sorted { $0.importedAt > $1.importedAt }
            .prefix(6).compactMap { connection in
                connection.samples.first.map { IntegrationItem(id: $0.id, title: $0.title, text: $0.text, source: connection.provider.name + " · " + $0.source, date: $0.date) }
            }
    }
    static func demoItems(_ provider: IntegrationProvider) -> [IntegrationItem] {
        let examples: [(String, String)]
        switch provider.group {
        case .ai: examples = [("The work I want to do", "I want to build something that helps people feel understood. The best conversations leave me with a better question, not just a quick answer."), ("How I recharge", "Walking by the lake without headphones makes room for my own thoughts. I like ending the day with one honest conversation.")]
        case .social: examples = [("A weekend worth keeping", "A long walk through Toronto, coffee with friends and an evening without a rigid plan."), ("What I keep coming back to", "Small venues, shared meals, local art and people who are curious enough to try something new.")]
        case .knowledge: examples = [("A note to myself", "Make time for the people who show up. Leave enough space in the week for the unexpected."), ("An idea I keep returning to", "Understanding someone takes more than collecting interests. It means learning what they notice and why it matters.")]
        case .routine: examples = [("Room for a conversation", "Thursday evening: a walk by the waterfront and dinner with a friend."), ("A small weekly ritual", "Sunday morning: reflect on the week, call family and leave the afternoon open.")]
        }
        return examples.enumerated().map { index, value in IntegrationItem(id: "demo-\(provider.rawValue)-\(index)", title: value.0, text: value.1, source: "Demo preview") }
    }
}
