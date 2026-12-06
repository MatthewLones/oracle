import Foundation

enum PostPurpose: String, Codable, CaseIterable, Identifiable {
    case dailyReflection, note, eventProposal
    var id: String { rawValue }
    var title: String {
        switch self { case .dailyReflection: "Daily reflection"; case .note: "Note"; case .eventProposal: "Event proposal" }
    }
}

struct PublicationMedia: Codable, Hashable, Identifiable {
    var id = UUID().uuidString
    var filename: String
    var kind: MediaKind
    var date: Date
}

struct PublicationDraft: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var items: [PublicationMedia]
    var purpose: PostPurpose = .dailyReflection
    var questionID: String? = nil
    var questionText: String? = nil
}

struct PublicationAudience: Codable, Hashable {
    var mainTierID: String? = nil
    var groupIDs: Set<String> = []
    var recipientIDs: Set<String> = []
    static let privateOnly = PublicationAudience()
    var isPrivate: Bool { recipientIDs.isEmpty }
    func permits(ownerID: String, viewerID: String) -> Bool { ownerID == viewerID || recipientIDs.contains(viewerID) }
}

struct PublicationOptions {
    var purpose: PostPurpose = .dailyReflection
    var audience: PublicationAudience = .privateOnly
    var eventID: String? = nil
    var newEvent: TribeEvent? = nil
    var includeInBook = true
    var bookRecipientIDs: Set<String> = []
    var discoveryEligible = false
}

struct PostContext: Codable, Hashable {
    var purpose: PostPurpose
    var audience: PublicationAudience
    var eventID: String?
    var questionID: String?
    var questionText: String?
    var includeInBook: Bool
    var bookRecipientIDs: Set<String>
    var discoveryEligible: Bool
}

struct TribeEvent: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var hostID: String
    var title: String
    var details: String = ""
    var placeName: String = ""
    var latitude: Double? = nil
    var longitude: Double? = nil
    var startDate: Date
    var endDate: Date? = nil
    var timeZoneID: String = TimeZone.current.identifier
    var audience: PublicationAudience = .privateOnly
    var goingIDs: Set<String> = []
    var notGoingIDs: Set<String> = []
    var integrationReferences: [String: String] = [:]
}

struct SourceReference: Codable, Hashable, Identifiable {
    var postID: String
    var seconds: Double = 0
    var id: String { "\(postID)-\(seconds)" }
}

struct SummaryBullet: Codable, Identifiable, Hashable {
    var id: String
    var text: String
    var reference: SourceReference
}

struct TribeState: Codable {
    var version = 1
    var posts: [String: PostContext] = [:]
    var drafts: [PublicationDraft] = []
    var events: [TribeEvent] = []
    var seededCatalogs: Set<String> = []
    // Retained separately from typed feature records, and merged back on encode.
    var retainedFields: [String: PreservedFeatureJSON] = [:]
    private var retainedPostEntries: [String: PreservedFeatureJSON] = [:]
    private var retainedDraftEntries: [RetainedArrayEntry] = []
    private var retainedEventEntries: [RetainedArrayEntry] = []
    private var additionalFields: [String: PreservedFeatureJSON] = [:]
    private var retainedRoot: PreservedFeatureJSON? = nil
}

/// JSON values retained when a newer or damaged feature record cannot be read.
/// Decimal avoids rounding unknown numeric fields through a Double conversion.
indirect enum PreservedFeatureJSON: Codable, Equatable {
    case null, bool(Bool), string(String), number(Decimal)
    case array([PreservedFeatureJSON]), object([String: PreservedFeatureJSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let value = try? c.decode(Bool.self) { self = .bool(value) }
        else if let value = try? c.decode(String.self) { self = .string(value) }
        else if let value = try? c.decode(Decimal.self) { self = .number(value) }
        else if let value = try? c.decode([PreservedFeatureJSON].self) { self = .array(value) }
        else { self = .object(try c.decode([String: PreservedFeatureJSON].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let value): try c.encode(value)
        case .string(let value): try c.encode(value)
        case .number(let value): try c.encode(value)
        case .array(let value): try c.encode(value)
        case .object(let value): try c.encode(value)
        }
    }
}

private struct FeatureKey: CodingKey, Hashable {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ value: String) { stringValue = value }
    init?(stringValue: String) { self.init(stringValue) }
    init?(intValue: Int) { return nil }
}

private struct RetainedArrayEntry {
    let index: Int
    let value: PreservedFeatureJSON
}

/// Only raw fields displaced by newly written typed values need a side payload.
/// Malformed peers remain inline at their original dictionary key/array position.
private struct FeatureRecoveryPayload: Codable {
    var format = 1
    var fields: [String: PreservedFeatureJSON] = [:]
    var shadowedPosts: [String: PreservedFeatureJSON] = [:]
    var root: PreservedFeatureJSON? = nil
    var isEmpty: Bool { fields.isEmpty && shadowedPosts.isEmpty && root == nil }
}

extension TribeState {
    private static var recoveryKey: String { "__tribePreserved" }
    private static var knownKeys: Set<String> { ["version", "posts", "drafts", "events", "seededCatalogs", recoveryKey] }

    init(from decoder: Decoder) throws {
        self.init()
        guard let c = try? decoder.container(keyedBy: FeatureKey.self) else {
            retainedRoot = try PreservedFeatureJSON(from: decoder)
            return
        }
        if let payload = try? c.decode(FeatureRecoveryPayload.self, forKey: FeatureKey(Self.recoveryKey)), payload.format == 1 {
            retainedFields = payload.fields
            retainedPostEntries = payload.shadowedPosts
            retainedRoot = payload.root
        } else if c.contains(FeatureKey(Self.recoveryKey)) {
            retainedFields[Self.recoveryKey] = try c.decode(PreservedFeatureJSON.self, forKey: FeatureKey(Self.recoveryKey))
        }
        for key in c.allKeys where !Self.knownKeys.contains(key.stringValue) {
            additionalFields[key.stringValue] = try c.decode(PreservedFeatureJSON.self, forKey: key)
        }
        let versionKey = FeatureKey("version")
        if c.contains(versionKey) {
            if let value = try? c.decode(Int.self, forKey: versionKey) { version = value }
            else { retainedFields["version"] = try c.decode(PreservedFeatureJSON.self, forKey: versionKey) }
        }
        let postsKey = FeatureKey("posts")
        if c.contains(postsKey) {
            if let entries = try? c.nestedContainer(keyedBy: FeatureKey.self, forKey: postsKey) {
                for key in entries.allKeys {
                    if let value = try? entries.decode(PostContext.self, forKey: key) { posts[key.stringValue] = value }
                    else { retainedPostEntries[key.stringValue] = try entries.decode(PreservedFeatureJSON.self, forKey: key) }
                }
            } else { retainedFields["posts"] = try c.decode(PreservedFeatureJSON.self, forKey: postsKey) }
        }
        let draftsKey = FeatureKey("drafts")
        if c.contains(draftsKey) {
            if var entries = try? c.nestedUnkeyedContainer(forKey: draftsKey) {
                while !entries.isAtEnd {
                    let index = entries.currentIndex
                    let entry = try entries.superDecoder()
                    if let value = try? PublicationDraft(from: entry) { drafts.append(value) }
                    else { retainedDraftEntries.append(RetainedArrayEntry(index: index, value: try PreservedFeatureJSON(from: entry))) }
                }
            } else { retainedFields["drafts"] = try c.decode(PreservedFeatureJSON.self, forKey: draftsKey) }
        }
        let eventsKey = FeatureKey("events")
        if c.contains(eventsKey) {
            if var entries = try? c.nestedUnkeyedContainer(forKey: eventsKey) {
                while !entries.isAtEnd {
                    let index = entries.currentIndex
                    let entry = try entries.superDecoder()
                    if let value = try? TribeEvent(from: entry) { events.append(value) }
                    else { retainedEventEntries.append(RetainedArrayEntry(index: index, value: try PreservedFeatureJSON(from: entry))) }
                }
            } else { retainedFields["events"] = try c.decode(PreservedFeatureJSON.self, forKey: eventsKey) }
        }
        let seedsKey = FeatureKey("seededCatalogs")
        if c.contains(seedsKey) {
            if let value = try? c.decode(Set<String>.self, forKey: seedsKey) { seededCatalogs = value }
            else { retainedFields["seededCatalogs"] = try c.decode(PreservedFeatureJSON.self, forKey: seedsKey) }
        }
    }

    func encode(to encoder: Encoder) throws {
        if let retainedRoot, posts.isEmpty, drafts.isEmpty, events.isEmpty, seededCatalogs.isEmpty, version == 1 {
            try retainedRoot.encode(to: encoder)
            return
        }
        var c = encoder.container(keyedBy: FeatureKey.self)
        for (key, value) in additionalFields { try c.encode(value, forKey: FeatureKey(key)) }
        var payload = FeatureRecoveryPayload(fields: retainedFields, root: retainedRoot)
        if let raw = retainedFields["version"], version == 1 { try c.encode(raw, forKey: FeatureKey("version")); payload.fields.removeValue(forKey: "version") }
        else { try c.encode(version, forKey: FeatureKey("version")) }
        if let raw = retainedFields["posts"], posts.isEmpty && retainedPostEntries.isEmpty {
            try c.encode(raw, forKey: FeatureKey("posts")); payload.fields.removeValue(forKey: "posts")
        } else {
            var entries = c.nestedContainer(keyedBy: FeatureKey.self, forKey: FeatureKey("posts"))
            for (key, value) in retainedPostEntries {
                if posts[key] == nil { try entries.encode(value, forKey: FeatureKey(key)) }
                else { payload.shadowedPosts[key] = value }
            }
            for (key, value) in posts { try entries.encode(value, forKey: FeatureKey(key)) }
        }
        if let raw = retainedFields["drafts"], drafts.isEmpty && retainedDraftEntries.isEmpty {
            try c.encode(raw, forKey: FeatureKey("drafts")); payload.fields.removeValue(forKey: "drafts")
        } else {
            var entries = c.nestedUnkeyedContainer(forKey: FeatureKey("drafts"))
            try Self.encodeMixed(drafts, retained: retainedDraftEntries, into: &entries)
        }
        if let raw = retainedFields["events"], events.isEmpty && retainedEventEntries.isEmpty {
            try c.encode(raw, forKey: FeatureKey("events")); payload.fields.removeValue(forKey: "events")
        } else {
            var entries = c.nestedUnkeyedContainer(forKey: FeatureKey("events"))
            try Self.encodeMixed(events, retained: retainedEventEntries, into: &entries)
        }
        if let raw = retainedFields["seededCatalogs"], seededCatalogs.isEmpty {
            try c.encode(raw, forKey: FeatureKey("seededCatalogs")); payload.fields.removeValue(forKey: "seededCatalogs")
        } else { try c.encode(seededCatalogs, forKey: FeatureKey("seededCatalogs")) }
        if !payload.isEmpty { try c.encode(payload, forKey: FeatureKey(Self.recoveryKey)) }
    }

    private static func encodeMixed<Value: Encodable>(_ values: [Value], retained: [RetainedArrayEntry], into c: inout UnkeyedEncodingContainer) throws {
        var next = 0
        for raw in retained.sorted(by: { $0.index < $1.index }) {
            while c.count < raw.index && next < values.count { try c.encode(values[next]); next += 1 }
            try c.encode(raw.value)
        }
        while next < values.count { try c.encode(values[next]); next += 1 }
    }
}
