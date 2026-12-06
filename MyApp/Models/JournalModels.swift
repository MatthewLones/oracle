import Foundation

struct Person: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var username: String
    var avatar: String
    var homebase: String
    var age: Int? = nil
    var instagram: String? = nil
    var snapchat: String? = nil
    var phoneNumber: String? = nil
    var initials: String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }
}

struct RecordingDay: Identifiable {
    let date: Date
    let recordings: [JournalPhoto]
    var id: Date { date }
}

enum MediaKind: String, Codable {
    case photo, video, audio
}

struct JournalPhoto: Codable, Identifiable, Hashable {
    var id: String
    var ownerID: String
    var filename: String
    var date: Date
    var location: String
    var kind: MediaKind = .photo
    var isReflection = false
    var oracleCall: OracleCallMetadata? = nil
}

struct JournalComment: Codable, Identifiable, Hashable {
    var id: String
    var photoID: String
    var authorID: String
    var text: String
    var date: Date
}

struct ChatMessage: Codable, Identifiable, Hashable {
    var id: String
    var senderID: String
    var recipientID: String
    var text: String
    var photoID: String?
    var date: Date
    var replyToPhotoID: String? = nil
    var attachment: ChatMediaAttachment? = nil
    var activity: TorontoAdventure? = nil
}

struct ChatMediaAttachment: Codable, Hashable {
    enum Kind: String, Codable { case image, video, audio, gif }
    var filename: String
    var kind: Kind
    var duration: Double? = nil
    var waveform: [Double]? = nil
    var transcription: String? = nil
}

// New attachments must never make an older journal unreadable. A malformed or
// future attachment can be omitted while preserving its message and all posts.
extension ChatMessage {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        senderID = try values.decode(String.self, forKey: .senderID)
        recipientID = try values.decode(String.self, forKey: .recipientID)
        text = try values.decodeIfPresent(String.self, forKey: .text) ?? ""
        photoID = try values.decodeIfPresent(String.self, forKey: .photoID)
        date = try values.decode(Date.self, forKey: .date)
        replyToPhotoID = try values.decodeIfPresent(String.self, forKey: .replyToPhotoID)
        attachment = try? values.decodeIfPresent(ChatMediaAttachment.self, forKey: .attachment)
        activity = try? values.decodeIfPresent(TorontoAdventure.self, forKey: .activity)
    }
}

struct SeedData: Codable {
    var catalogVersion = 0
    var currentUserID: String
    var people: [Person]
    var photos: [JournalPhoto]
    var messages: [ChatMessage]
    var friendIDs: Set<String>
}

struct LocalState: Codable {
    var seed: SeedData
    var likedPhotoIDs: Set<String> = []
    var seenPhotoIDs: Set<String> = []
    var requestedPersonIDs: Set<String> = []
    var comments: [JournalComment] = []
    var notificationsEnabled = true
    var emailEnabled = false
    var hapticsEnabled = true
    var tribe = TribeState()
    var oracleOwnerVersion = 0
}

extension LocalState {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seed = try c.decode(SeedData.self, forKey: .seed)
        likedPhotoIDs = try c.decodeIfPresent(Set<String>.self, forKey: .likedPhotoIDs) ?? []
        seenPhotoIDs = try c.decodeIfPresent(Set<String>.self, forKey: .seenPhotoIDs) ?? []
        requestedPersonIDs = try c.decodeIfPresent(Set<String>.self, forKey: .requestedPersonIDs) ?? []
        comments = try c.decodeIfPresent([JournalComment].self, forKey: .comments) ?? []
        notificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? true
        emailEnabled = try c.decodeIfPresent(Bool.self, forKey: .emailEnabled) ?? false
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        // Optional feature data can never make an older journal unreadable.
        tribe = (try? c.decode(TribeState.self, forKey: .tribe)) ?? TribeState()
        oracleOwnerVersion = try c.decodeIfPresent(Int.self, forKey: .oracleOwnerVersion) ?? 0
    }
}

struct WeekGroup: Identifiable {
    let start: Date
    let photos: [JournalPhoto]
    var id: Date { start }
    var number: Int { JournalCalendar.calendar.component(.weekOfYear, from: start) }
    var label: String {
        let end = JournalCalendar.calendar.date(byAdding: .day, value: 6, to: start) ?? start
        return start.formatted(.dateTime.month(.abbreviated).day()) + " – "
            + end.formatted(.dateTime.month(.abbreviated).day())
    }
}

enum JournalCalendar {
    // A single calendar governs grouping, date navigation, and imported media.
    static var calendar: Calendar {
        var value = Calendar(identifier: .iso8601)
        value.timeZone = .current
        return value
    }

    static func weekStart(for date: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }
}


// Older journals predate the catalog and reflection fields. Their absence must
// never discard a user's saved recordings or profile edits.
extension JournalPhoto {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        ownerID = try values.decode(String.self, forKey: .ownerID)
        filename = try values.decode(String.self, forKey: .filename)
        date = try values.decode(Date.self, forKey: .date)
        location = try values.decodeIfPresent(String.self, forKey: .location) ?? ""
        kind = try values.decodeIfPresent(MediaKind.self, forKey: .kind) ?? .photo
        isReflection = try values.decodeIfPresent(Bool.self, forKey: .isReflection) ?? false
        oracleCall = try? values.decodeIfPresent(OracleCallMetadata.self, forKey: .oracleCall)
    }
}

extension SeedData {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        catalogVersion = try values.decodeIfPresent(Int.self, forKey: .catalogVersion) ?? 0
        currentUserID = try values.decode(String.self, forKey: .currentUserID)
        people = try values.decode([Person].self, forKey: .people)
        photos = try values.decode([JournalPhoto].self, forKey: .photos)
        messages = try values.decode([ChatMessage].self, forKey: .messages)
        friendIDs = try values.decode(Set<String>.self, forKey: .friendIDs)
    }
}

struct HomeFeedItem: Identifiable, Equatable {
    let personID: String
    let date: Date
    let photo: JournalPhoto?
    var event: TribeEvent? = nil
    var id: String { event.map { "event-\($0.id)" } ?? photo?.id ?? "empty-\(personID)-\(date.timeIntervalSinceReferenceDate)" }
}
