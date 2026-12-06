import Foundation
import Observation

@MainActor @Observable
final class AppStore {
    var state: LocalState {
        didSet { if !committingState { save() } }
    }
    var errorMessage: String?
    var lastRefresh: Date?
    var isRefreshing = false
    var isCapturingMedia = false
    var oracleFocused = false
    var connectionPoke: ConnectionPoke?
    var recordingSaveEvent: RecordingSaveEvent?
    var conversationDrafts: [String: String] = [:]
    var activityDrafts: [String: TorontoAdventure] = [:]
    var displayDate = Date()
    let tribes: FriendCircles
    let reflections: ReflectionJournal
    let journal: DailyJournalStore
    let integrations: IntegrationLibrary
    let sharedActivities: SharedActivityJournal

    @ObservationIgnored private let persistenceURL: URL
    @ObservationIgnored private var hasAppliedLaunchArguments = false
    @ObservationIgnored private var committingState = false
    @ObservationIgnored private var usesSnapshotDate = false

    init(persistenceURL: URL? = nil, seed: SeedData? = nil) {
        self.persistenceURL = persistenceURL ?? Self.defaultPersistenceURL
        integrations = IntegrationLibrary(directory: self.persistenceURL.deletingLastPathComponent().appending(path: "OracleIntegrations"))
        sharedActivities = SharedActivityJournal(url: self.persistenceURL.deletingLastPathComponent().appending(path: "shared-activities.json"))
        reflections = ReflectionJournal(directory: self.persistenceURL.deletingLastPathComponent().appending(path: "OracleReflections"))
        var processJournal = persistenceURL == nil && seed == nil
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--reset-demo") { processJournal = false }
        #endif
        journal = DailyJournalStore(directory: self.persistenceURL.deletingLastPathComponent().appending(path: "DailyJournal"), automaticProcessing: processJournal)
        tribes = FriendCircles(persistenceURL: persistenceURL == nil && seed == nil ? FriendCircles.defaultPersistenceURL : nil)
        let decoder = Self.decoder()
        let initialSeed = seed ?? Self.loadSeed()
        if let data = try? Data(contentsOf: self.persistenceURL),
           let saved = try? decoder.decode(LocalState.self, from: data),
           saved.seed.people.contains(where: { $0.id == saved.seed.currentUserID }) {
            state = seed == nil ? Self.migrate(saved, to: initialSeed) : saved
            if state.seed.catalogVersion != saved.seed.catalogVersion { save() }
        } else {
            state = LocalState(seed: initialSeed)
        }
        // Owner-requested, one-time account change. Keep every other account and its media.
        if seed == nil && state.oracleOwnerVersion < 1,
           let matt = state.seed.people.firstIndex(where: { $0.id == "matt" }) {
            state.seed.people[matt].name = "Matt Lones"
            state.seed.people[matt].username = "mattlones"
            state.seed.currentUserID = "matt"
            state.oracleOwnerVersion = 1
            save()
        }
        tribes.reconcile(friendIDs: friends.map(\.id))
        journal.prepareBaseline(people: state.seed.people, photos: state.seed.photos)
    }

    static var defaultPersistenceURL: URL {
        URL.documentsDirectory.appending(path: "journal-state.json")
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func loadSeed() -> SeedData {
        guard let url = Bundle.main.url(forResource: "accounts", withExtension: "json", subdirectory: "Media"),
              let data = try? Data(contentsOf: url),
              let seed = try? decoder().decode(SeedData.self, from: data),
              seed.people.contains(where: { $0.id == seed.currentUserID }) else {
            // Keep the app usable if a hand-edited manifest is incomplete.
            let me = Person(id: "evan", name: "Evan Johnstone", username: "johnstone_", avatar: "", homebase: "641")
            return SeedData(currentUserID: me.id, people: [me], photos: [], messages: [], friendIDs: [])
        }
        return seed
    }

    var me: Person {
        state.seed.people.first(where: { $0.id == state.seed.currentUserID }) ?? state.seed.people[0]
    }
    var people: [Person] { state.seed.people }
    var friends: [Person] { people.filter { $0.id != me.id && state.seed.friendIDs.contains($0.id) } }
    var suggestions: [Person] { people.filter { $0.id != me.id && !state.seed.friendIDs.contains($0.id) } }
    var feedPeople: [Person] { feedPeople(on: displayDate) }
    var feedPhotos: [JournalPhoto] { feedPhotos(on: displayDate) }

    func feedPeople(on date: Date) -> [Person] {
        ([me] + friends).filter { !feedPhotos(for: $0.id, on: date).isEmpty }
    }

    func feedPhotos(on date: Date) -> [JournalPhoto] {
        feedPeople(on: date).flatMap { feedPhotos(for: $0.id, on: date) }
    }

    func feedPhotos(for personID: String) -> [JournalPhoto] {
        feedPhotos(for: personID, on: displayDate)
    }

    func feedPhotos(for personID: String, on date: Date) -> [JournalPhoto] {
        photos(for: personID).filter { JournalCalendar.calendar.isDate($0.date, inSameDayAs: date) }
    }

    func person(_ id: String) -> Person? { people.first { $0.id == id } }
    func photo(_ id: String) -> JournalPhoto? { state.seed.photos.first { $0.id == id && canView($0) } }
    func photos(for personID: String) -> [JournalPhoto] {
        state.seed.photos.filter { $0.ownerID == personID && canView($0) }.sorted { $0.date < $1.date }
    }
    func photos(on date: Date) -> [JournalPhoto] {
        photos(for: me.id).filter { JournalCalendar.calendar.isDate($0.date, inSameDayAs: date) }
    }
    func recordingDays(for personID: String) -> [RecordingDay] {
        let calendar = JournalCalendar.calendar
        let recordings = photos(for: personID).filter { $0.kind == .video || $0.kind == .audio }
        let grouped = Dictionary(grouping: recordings) { calendar.startOfDay(for: $0.date) }
        var dates = Set(grouped.keys)
        if personID == me.id { dates.insert(calendar.startOfDay(for: displayDate)) }
        return dates.sorted(by: >).map { RecordingDay(date: $0, recordings: grouped[$0] ?? []) }
    }

    @discardableResult
    func switchAccount(to personID: String) -> Bool {
        guard person(personID) != nil, !isCapturingMedia else { return false }
        guard personID != me.id else { return true }
        var candidate = state
        candidate.seed.currentUserID = personID
        return commitState(candidate)
    }

    @discardableResult
    func updateProfileContacts(instagram: String, snapchat: String, phoneNumber: String) -> Bool {
        guard let index = state.seed.people.firstIndex(where: { $0.id == me.id }) else { return false }
        func clean(_ value: String) -> String? {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        var candidate = state
        candidate.seed.people[index].instagram = clean(instagram)
        candidate.seed.people[index].snapchat = clean(snapchat)
        candidate.seed.people[index].phoneNumber = clean(phoneNumber)
        return commitState(candidate)
    }

    @discardableResult
    func saveRecording(_ media: PublicationMedia, id: String,
                       purpose: PostPurpose = .dailyReflection,
                       questionID: String? = nil, questionText: String? = nil) -> Bool {
        guard media.kind == .video || media.kind == .audio else { return false }
        if let existing = state.seed.photos.first(where: { $0.id == "publication-\(id)-0" }),
           existing.ownerID != me.id { return false }
        let draft = PublicationDraft(id: id, items: [media], purpose: purpose,
                                     questionID: questionID, questionText: questionText)
        let isNew = !state.seed.photos.contains { $0.id == "publication-\(id)-0" }
        let saved = publish(draft: draft, options: PublicationOptions(purpose: purpose, includeInBook: false))
        if saved {
            let award = reflections.complete(ownerID: me.id, questionID: questionID, answerID: "publication-\(id)-0")
            if isNew {
                recordingSaveEvent = RecordingSaveEvent(postID: "publication-\(id)-0", kind: media.kind, points: award?.points ?? 0)
                if let photo = state.seed.photos.first(where: { $0.id == "publication-\(id)-0" }) { journal.enqueue(photo, store: self) }
            }
        }
        return saved
    }
    func weeks(for personID: String) -> [WeekGroup] {
        let grouped = Dictionary(grouping: photos(for: personID)) { JournalCalendar.weekStart(for: $0.date) }
        var starts = Set(grouped.keys)
        for offset in 0..<3 {
            if let date = JournalCalendar.calendar.date(byAdding: .weekOfYear, value: -offset, to: displayDate) {
                starts.insert(JournalCalendar.weekStart(for: date))
            }
        }
        return starts.sorted(by: >).map { WeekGroup(start: $0, photos: grouped[$0] ?? []) }
    }
    func postedWeeks(for personID: String) -> Int {
        Set(photos(for: personID).map { JournalCalendar.weekStart(for: $0.date) }).count
    }

    /// Daily reflections lead; every post on each author's selected day is
    /// retained. Changing one author's day never changes another author's feed.
    func homeFeed(selectedDates: [String: Date]) -> [HomeFeedItem] {
        let calendar = JournalCalendar.calendar
        let authors = friends + [me]
        var items: [HomeFeedItem] = []
        for person in authors {
            let day = selectedDates[person.id] ?? photos(for: person.id).last.map {
                calendar.startOfDay(for: $0.date)
            } ?? calendar.startOfDay(for: displayDate)
            let posts = feedPhotos(for: person.id, on: day).filter { photo in
                guard let context = postContext(for: photo.id) else { return true }
                // A saved-only question answer belongs to its private library
                // and optional book edition, not the social feed.
                return context.questionID == nil || !context.audience.isPrivate
            }
            if posts.isEmpty {
                items.append(HomeFeedItem(personID: person.id, date: day, photo: nil))
            } else {
                items += posts.map { HomeFeedItem(personID: person.id, date: day, photo: $0) }
            }
        }
        let ranks = Dictionary(uniqueKeysWithValues: authors.enumerated().map { ($1.id, $0) })
        let eventPages = EventSection.available.events(from: visibleEvents, viewerID: me.id, now: displayDate)
            .filter { !$0.notGoingIDs.contains(me.id) }
            .map { HomeFeedItem(personID: $0.hostID, date: $0.startDate, photo: nil, event: $0) }
        return eventPages + items.sorted { lhs, rhs in
            let leftReflection = lhs.photo?.isReflection ?? true, rightReflection = rhs.photo?.isReflection ?? true
            if leftReflection != rightReflection { return leftReflection }
            if lhs.personID != rhs.personID { return ranks[lhs.personID, default: 0] < ranks[rhs.personID, default: 0] }
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            if lhs.photo?.date != rhs.photo?.date { return (lhs.photo?.date ?? lhs.date) < (rhs.photo?.date ?? rhs.date) }
            return lhs.id < rhs.id
        }
    }

    static func migrate(_ saved: LocalState, to catalog: SeedData) -> LocalState {
        guard saved.seed.catalogVersion < catalog.catalogVersion else { return saved }
        var result = saved
        // Preserve the historic v2 migration, but never retire people during a
        // later catalog upgrade (including new Matt media/profile).
        let retired: Set<String> = saved.seed.catalogVersion < 2
            ? Set(["matt", "parisa", "veri", "erin", "ella"]).subtracting([saved.seed.currentUserID]) : []
        result.seed.people.removeAll { retired.contains($0.id) }
        result.seed.photos.removeAll { retired.contains($0.ownerID) }
        result.seed.messages.removeAll { retired.contains($0.senderID) || retired.contains($0.recipientID) }
        result.seed.friendIDs.subtract(retired)
        result.requestedPersonIDs.subtract(retired)
        for person in catalog.people {
            if !result.seed.people.contains(where: { $0.id == person.id }) { result.seed.people.append(person) }
        }
        for var photo in catalog.photos where !result.seed.photos.contains(where: { $0.id == photo.id }) {
            // Keep the current account ID even if an older journal uses another ID.
            if photo.ownerID == "evan" && saved.seed.catalogVersion < 2 { photo.ownerID = saved.seed.currentUserID }
            // Existing users may have deleted their original bundled photos.
            if (saved.seed.catalogVersion < 2 && photo.isReflection) || photo.id.hasPrefix("tribe-2026-12-") {
                result.seed.photos.append(photo)
            }
        }
        result.seed.friendIDs.formUnion(catalog.friendIDs.subtracting([result.seed.currentUserID]))
        let validPhotos = Set(result.seed.photos.map(\.id))
        result.comments.removeAll { !validPhotos.contains($0.photoID) || retired.contains($0.authorID) }
        result.likedPhotoIDs.formIntersection(validPhotos)
        result.seenPhotoIDs.formIntersection(validPhotos)
        result.seed.catalogVersion = catalog.catalogVersion
        return result
    }

    func toggleLike(_ photoID: String) {
        guard photo(photoID) != nil else { return }
        if state.likedPhotoIDs.contains(photoID) { state.likedPhotoIDs.remove(photoID) }
        else { state.likedPhotoIDs.insert(photoID) }
    }
    func markSeen(_ photoID: String) {
        guard !state.seenPhotoIDs.contains(photoID) else { return }
        state.seenPhotoIDs.insert(photoID)
    }
    func addComment(_ text: String, to photoID: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, photo(photoID) != nil else { return }
        state.comments.append(JournalComment(id: UUID().uuidString, photoID: photoID,
                                            authorID: me.id, text: trimmed, date: Date()))
    }
    func comments(for photoID: String) -> [JournalComment] {
        state.comments.filter { $0.photoID == photoID }.sorted { $0.date < $1.date }
    }
    func requestFriend(_ personID: String) {
        guard personID != me.id, person(personID) != nil, !state.seed.friendIDs.contains(personID) else { return }
        if state.requestedPersonIDs.contains(personID) { state.requestedPersonIDs.remove(personID) }
        else { state.requestedPersonIDs.insert(personID) }
    }
    func acceptDiscoveredFriend(_ personID: String) {
        guard personID != me.id, person(personID) != nil, !state.seed.friendIDs.contains(personID) else { return }
        var candidate = state
        candidate.seed.friendIDs.insert(personID); candidate.requestedPersonIDs.remove(personID)
        if commitState(candidate) { tribes.reconcile(friendIDs: friends.map(\.id)) }
    }
    func messages(with personID: String) -> [ChatMessage] {
        state.seed.messages.filter {
            ($0.senderID == me.id && $0.recipientID == personID)
                || ($0.senderID == personID && $0.recipientID == me.id)
        }.sorted { $0.date < $1.date }
    }
    var conversations: [Person] {
        people.filter { $0.id != me.id && !messages(with: $0.id).isEmpty }.sorted {
            (messages(with: $0.id).last?.date ?? .distantPast)
                > (messages(with: $1.id).last?.date ?? .distantPast)
        }
    }
    @discardableResult
    func sendMessage(_ text: String, to personID: String, photoID: String? = nil,
                     replyToPhotoID: String? = nil, attachment: ChatMediaAttachment? = nil, activity: TorontoAdventure? = nil) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!trimmed.isEmpty || photoID != nil || attachment != nil || activity != nil),
              personID != me.id, person(personID) != nil else { return nil }
        if let photoID {
            guard let source = photo(photoID), canView(source, viewerID: personID) else {
                errorMessage = "This post isn't shared with that person. Its audience has not been changed."
                return nil
            }
        }
        if let attachment {
            guard attachment.filename.hasPrefix("Chat/"), MediaLibrary.shared.url(for: attachment.filename) != nil else { return nil }
        }
        let reference = replyToPhotoID.flatMap { id in photo(id)?.ownerID == personID ? id : nil }
        let id = UUID().uuidString
        var media = attachment
        if let samples = media?.waveform { media?.waveform = Array(samples.prefix(256)).map { $0.isFinite ? min(1, max(0, $0)) : 0 } }
        if let duration = media?.duration, !duration.isFinite || duration < 0 { media?.duration = nil }
        state.seed.messages.append(ChatMessage(id: id, senderID: me.id,
            recipientID: personID, text: trimmed, photoID: photoID, date: Date(), replyToPhotoID: reference, attachment: media, activity: activity))
        return id
    }
    func updateMessageTranscription(_ text: String, messageID: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = state.seed.messages.firstIndex(where: { $0.id == messageID }),
              state.seed.messages[index].attachment?.kind == .audio else { return }
        state.seed.messages[index].attachment?.transcription = clean
    }
    func updateMessageWaveform(_ samples: [Double], messageID: String) {
        guard !samples.isEmpty, let index = state.seed.messages.firstIndex(where: { $0.id == messageID }),
              state.seed.messages[index].attachment?.kind == .audio else { return }
        state.seed.messages[index].attachment?.waveform = Array(samples.prefix(256)).map { $0.isFinite ? min(1, max(0, $0)) : 0 }
    }
    func updateProfile(name: String, username: String, homebase: String, avatar: String? = nil) {
        guard let index = state.seed.people.firstIndex(where: { $0.id == me.id }) else { return }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanUsername.isEmpty else { return }
        state.seed.people[index].name = cleanName
        state.seed.people[index].username = cleanUsername
        state.seed.people[index].homebase = homebase.trimmingCharacters(in: .whitespacesAndNewlines)
        if let avatar { state.seed.people[index].avatar = avatar }
    }
    func updateProfileAge(_ age: Int?) {
        guard let index = state.seed.people.firstIndex(where: { $0.id == me.id }) else { return }
        state.seed.people[index].age = age.flatMap { (1...120).contains($0) ? $0 : nil }
    }
    @discardableResult
    func updateProfileAvatar(_ filename: String) -> Bool {
        guard filename.hasPrefix("ProfileAvatars/"),
              MediaLibrary.shared.url(for: filename) != nil,
              MediaLibrary.shared.image(for: filename) != nil,
              let index = state.seed.people.firstIndex(where: { $0.id == state.seed.currentUserID }) else { return false }
        state.seed.people[index].avatar = filename
        return true
    }
    func addMedia(filename: String, kind: MediaKind, date: Date) -> String {
        let id = UUID().uuidString
        state.seed.photos.append(JournalPhoto(id: id, ownerID: me.id, filename: filename,
                                             date: date, location: "", kind: kind, isReflection: kind == .video || kind == .audio || filename.hasPrefix("Notes/")))
        return id
    }
    func removePhoto(_ id: String) {
        guard photo(id)?.ownerID == me.id else { return }
        state.seed.photos.removeAll { $0.id == id }
        state.comments.removeAll { $0.photoID == id }
        state.likedPhotoIDs.remove(id)
        state.seenPhotoIDs.remove(id)
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        // A short minimum dwell keeps the native progress indicator perceptible
        // even though this local-only frontend has no network request to await.
        try? await Task.sleep(for: .milliseconds(500))
        lastRefresh = Date()
    }

    func applyLaunchArguments() {
        guard !hasAppliedLaunchArguments else { return }
        hasAppliedLaunchArguments = true
        let arguments = ProcessInfo.processInfo.arguments
        #if DEBUG && targetEnvironment(simulator)
        if arguments.contains("--reset-demo") {
            state = LocalState(seed: Self.loadSeed())
            NoteDraftStore.resetAll()
            reflections.resetPreview()
            integrations.resetPreview()
            sharedActivities.resetPreview()
            journal.resetPreview(people: state.seed.people, photos: state.seed.photos)
        }
        if arguments.contains("--snapshot") {
            usesSnapshotDate = true
            displayDate = ISO8601DateFormatter().date(from: "2026-12-03T17:00:00Z") ?? Date()
        }
        OracleCallPreview.install(in: self)
        #endif
        if arguments.contains("--dark") { UserDefaults.standard.set("dark", forKey: "appearance") }
        if arguments.contains("--light") { UserDefaults.standard.set("light", forKey: "appearance") }
    }

    func refreshDisplayDate(now: Date = Date()) {
        guard !usesSnapshotDate else { return }
        displayDate = now
    }

    @discardableResult
    func commitState(_ candidate: LocalState) -> Bool {
        guard write(candidate) else { return false }
        committingState = true
        state = candidate
        committingState = false
        errorMessage = nil
        return true
    }

    private func save() { _ = write(state) }

    private func write(_ candidate: LocalState) -> Bool {
        do {
            try FileManager.default.createDirectory(at: persistenceURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(candidate).write(to: persistenceURL, options: .atomic)
            return true
        } catch {
            errorMessage = "Your changes couldn't be saved. \(error.localizedDescription)"
            return false
        }
    }
}

