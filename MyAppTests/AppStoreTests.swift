import AVFoundation
import XCTest
import UIKit
@testable import MyApp

@MainActor
final class AppStoreTests: XCTestCase {
    private func makeURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "state.json")
    }

    func testBundledResourcesAndFontLoad() {
        let seed = AppStore.loadSeed()
        XCTAssertEqual(seed.currentUserID, "evan", "The editable seed manifest must be in the app bundle.")
        XCTAssertEqual(Set(seed.people.map(\.id)), ["evan", "tristan", "jiv", "juan", "brett", "justin", "liam", "matt", "sophie", "talia"])
        XCTAssertNotNil(UIFont(name: JournalStyle.headingFontName, size: 44))
        for photo in seed.photos where photo.kind == .photo {
            XCTAssertNotNil(MediaLibrary.shared.image(for: photo.filename), "Missing media: \(photo.filename)")
        }
        for person in seed.people where !person.avatar.isEmpty {
            XCTAssertNotNil(MediaLibrary.shared.image(for: person.avatar), "Missing avatar: \(person.avatar)")
        }
    }

    func testLocalChangesSurviveRelaunch() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: url)
        store.toggleLike("jiv-reflection-2026-12-03")
        store.addComment("  Nice work!  ", to: "jiv-reflection-2026-12-03")
        store.sendMessage("Hello!", to: "jiv")
        store.updateProfile(name: "Evan", username: "evan_test", homebase: "Toronto")
        let restored = AppStore(persistenceURL: url)
        XCTAssertTrue(restored.state.likedPhotoIDs.contains("jiv-reflection-2026-12-03"))
        XCTAssertEqual(restored.comments(for: "jiv-reflection-2026-12-03").last?.text, "Nice work!")
        XCTAssertEqual(restored.messages(with: "jiv").last?.text, "Hello!")
        XCTAssertEqual(restored.me.username, "evan_test")
        XCTAssertEqual(restored.me.homebase, "Toronto")
    }

    func testWhitespaceAndUnknownRecipientsAreRejected() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: url)
        let count = store.state.seed.messages.count
        store.sendMessage("  \n  ", to: "jiv")
        store.sendMessage("Hello", to: "missing-user")
        store.addComment("  ", to: "jiv-reflection-2026-12-03")
        store.toggleLike("missing-photo")
        XCTAssertEqual(store.state.seed.messages.count, count)
        XCTAssertTrue(store.state.comments.isEmpty)
        XCTAssertTrue(store.state.likedPhotoIDs.isEmpty)
    }

    func testPhotoDeletionOnlyAffectsOwnJournalAndClearsInteractions() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: url)
        store.toggleLike("evan-selfie")
        store.addComment("A memory", to: "evan-selfie")
        store.removePhoto("jiv-reflection-2026-12-03")
        XCTAssertNotNil(store.photo("jiv-reflection-2026-12-03"))
        store.removePhoto("evan-selfie")
        XCTAssertNil(store.photo("evan-selfie"))
        XCTAssertFalse(store.state.likedPhotoIDs.contains("evan-selfie"))
        XCTAssertTrue(store.comments(for: "evan-selfie").isEmpty)
    }

    func testFeedOnlyIncludesTheRequestedDay() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: url)
        store.displayDate = ISO8601DateFormatter().date(from: "2026-12-03T17:00:00Z")!
        let friday = ISO8601DateFormatter().date(from: "2026-11-27T17:00:00Z")!
        let saturday = ISO8601DateFormatter().date(from: "2026-11-28T17:00:00Z")!
        let wednesday = ISO8601DateFormatter().date(from: "2026-12-02T17:00:00Z")!
        XCTAssertEqual(Set(store.feedPeople.map(\.id)), ["evan", "tristan", "jiv", "juan"])
        XCTAssertEqual(store.feedPhotos.count, 5)
        XCTAssertEqual(store.feedPeople(on: friday).map(\.id), ["evan"])
        XCTAssertEqual(store.feedPhotos(on: friday).map(\.id),
                       ["evan-desk", "evan-selfie", "evan-closeup", "evan-seated"])
        XCTAssertEqual(store.photos(on: friday).map(\.id), store.feedPhotos(on: friday).map(\.id))
        XCTAssertEqual(store.feedPhotos(on: saturday).map(\.id), ["evan-helmet"])
        XCTAssertEqual(store.feedPhotos(on: wednesday).map(\.id), ["evan-hike"])
        XCTAssertEqual(store.displayDate, ISO8601DateFormatter().date(from: "2026-12-03T17:00:00Z")!,
                       "Previewing another day must not change the app's clock or other tabs.")
    }

    func testAudioImportsRemainPlayableAfterPersistence() throws {
        let persistence = makeURL()
        let source = persistence.deletingLastPathComponent().appending(path: "recording.m4a")
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        var file: AVAudioFile? = try AVAudioFile(forWriting: source, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1
        ])
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file!.processingFormat, frameCapacity: 4_410))
        buffer.frameLength = 4_410
        if let samples = buffer.floatChannelData?[0] {
            for index in 0..<4_410 { samples[index] = sin(Float(index) * 0.06) * 0.1 }
        }
        try file?.write(from: buffer)
        file = nil // Finish the AAC container before importing it.
        let filename = try MediaLibrary.shared.storeAudio(source)
        let imported = try XCTUnwrap(MediaLibrary.shared.url(for: filename))
        defer { try? FileManager.default.removeItem(at: imported) }
        let store = AppStore(persistenceURL: persistence)
        let date = ISO8601DateFormatter().date(from: "2026-12-01T17:00:00Z")!
        let id = store.addMedia(filename: filename, kind: .audio, date: date)
        let restored = AppStore(persistenceURL: persistence)
        XCTAssertEqual(restored.photo(id)?.kind, .audio)
        XCTAssertEqual(restored.photos(on: date).last?.id, id)
        XCTAssertGreaterThan(try AVAudioPlayer(contentsOf: imported).duration, 0.05)
    }

    func testNotesRenderAsPersistedImagesWithoutClippingLongText() throws {
        let short = NoteCardRenderer.image(text: "A small thought.")
        XCTAssertEqual(short.size, CGSize(width: 1080, height: 1440))
        let long = NoteCardRenderer.image(text: String(repeating: "A longer thought worth remembering.\n", count: 35))
        XCTAssertGreaterThan(long.size.height, short.size.height)
        let filename = try MediaLibrary.shared.storeNote(long)
        let imported = try XCTUnwrap(MediaLibrary.shared.url(for: filename))
        defer { try? FileManager.default.removeItem(at: imported) }
        XCTAssertEqual(MediaLibrary.shared.image(for: filename)?.size, long.size)
    }

    func testSavedNoteAppearanceAdaptsAfterReloadWithoutChangingJournalSchema() throws {
        let filename = try MediaLibrary.shared.storeNote(text: "A thought.\nKeep the same words.", appearance: .dark)
        let imageURL = try XCTUnwrap(MediaLibrary.shared.url(for: filename))
        defer {
            try? FileManager.default.removeItem(at: imageURL)
            try? FileManager.default.removeItem(at: imageURL.appendingPathExtension("json"))
        }
        let persistence = makeURL()
        defer { try? FileManager.default.removeItem(at: persistence.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: persistence)
        let id = store.addMedia(filename: filename, kind: .photo, date: Date())
        let restored = AppStore(persistenceURL: persistence)
        XCTAssertEqual(restored.photo(id)?.filename, filename)
        let library = MediaLibrary()
        let light = try XCTUnwrap(library.image(for: filename, appearance: .light))
        let dark = try XCTUnwrap(library.image(for: filename, appearance: .dark))
        XCTAssertEqual(light.size, dark.size)
        XCTAssertGreaterThan(try backgroundBrightness(light), 245)
        XCTAssertLessThan(try backgroundBrightness(dark), 10)
        XCTAssertGreaterThan(try backgroundBrightness(try XCTUnwrap(library.image(for: filename, appearance: .light))), 245,
                             "The image cache must distinguish appearances.")
    }

    func testUpgradePreservesOwnJournalAndEditsAndNeverReimportsDeletedPosts() throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        var old = LocalState(seed: AppStore.loadSeed())
        old.seed.catalogVersion = 0
        old.seed.people = [Person(id: "evan", name: "My edited name", username: "my_handle", avatar: "Imports/custom.jpg", homebase: "Toronto"),
                           Person(id: "parisa", name: "Old demo", username: "demo", avatar: "", homebase: "")]
        let date = Date()
        old.seed.photos = [JournalPhoto(id: "my-note", ownerID: "evan", filename: "Notes/saved.png", date: date, location: ""),
                           JournalPhoto(id: "old-demo-post", ownerID: "parisa", filename: "old.jpg", date: date, location: "")]
        old.seed.messages = [ChatMessage(id: "old", senderID: "parisa", recipientID: "evan", text: "Demo", date: date)]
        old.likedPhotoIDs = ["my-note", "old-demo-post"]
        old.comments = [JournalComment(id: "comment", photoID: "my-note", authorID: "evan", text: "Keep me", date: date)]
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(old)
        // Simulate the exact pre-upgrade schema, without either new field.
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var seed = try XCTUnwrap(object["seed"] as? [String: Any]); seed.removeValue(forKey: "catalogVersion")
        var photos = try XCTUnwrap(seed["photos"] as? [[String: Any]])
        for i in photos.indices { photos[i].removeValue(forKey: "isReflection") }
        seed["photos"] = photos; object["seed"] = seed
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let upgraded = AppStore(persistenceURL: url)
        XCTAssertEqual(upgraded.me.name, "My edited name")
        XCTAssertEqual(upgraded.me.avatar, "Imports/custom.jpg")
        XCTAssertNotNil(upgraded.photo("my-note"))
        XCTAssertNil(upgraded.person("parisa")); XCTAssertNil(upgraded.photo("old-demo-post"))
        XCTAssertEqual(upgraded.comments(for: "my-note").first?.text, "Keep me")
        XCTAssertEqual(upgraded.state.likedPhotoIDs, ["my-note"])
        XCTAssertEqual(Set(upgraded.friends.map(\.id)), AppStore.loadSeed().friendIDs)
        let reflection = "evan-matt-reflection-2026-12-03"
        upgraded.removePhoto(reflection)
        let restored = AppStore(persistenceURL: url)
        XCTAssertNil(restored.photo(reflection), "A deleted bundled reflection must stay deleted after relaunch.")
        XCTAssertEqual(restored.state.seed.photos.filter { $0.id == "jiv-reflection-2026-12-03" }.count, 1)
    }

    func testHomeKeepsAllSevenPostsAndChangesDatesOnlyForThatAuthor() throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: url)
        let day = ISO8601DateFormatter().date(from: "2026-12-03T17:00:00Z")!
        let ownerID = store.me.id
        store.state.seed.photos.removeAll { $0.ownerID == ownerID }
        for index in 0..<7 {
            _ = store.addMedia(filename: "Notes/\(index).png", kind: .photo, date: day.addingTimeInterval(Double(index)))
        }
        let initial = store.homeFeed(selectedDates: [:])
        XCTAssertEqual(initial.filter { $0.personID == store.me.id }.count, 7)
        XCTAssertEqual(initial.filter { $0.personID == "jiv" }.count, 2)
        let yesterday = JournalCalendar.calendar.date(byAdding: .day, value: -1, to: day)!
        let changed = store.homeFeed(selectedDates: [store.me.id: yesterday])
        XCTAssertEqual(changed.filter { $0.personID == store.me.id }.count, 1)
        XCTAssertNil(changed.first { $0.personID == store.me.id }?.photo)
        XCTAssertEqual(initial.filter { $0.personID != store.me.id }, changed.filter { $0.personID != store.me.id })
        XCTAssertEqual(Set(initial.compactMap { $0.photo?.id }).count, initial.count)
    }

    func testNewReflectionVideosAndAllAnimalAvatarsAreBundled() async throws {
        XCTAssertEqual(DiscoveryAvatarCatalog.filenames.count, 48)
        XCTAssertEqual(Set(DiscoveryAvatarCatalog.filenames).count, 48)
        for index in 0..<48 {
            XCTAssertNotNil(MediaLibrary.shared.image(for: DiscoveryAvatarCatalog.filename(seed: index)))
        }
        let seed = AppStore.loadSeed()
        let reflections = seed.photos.filter(\.isReflection)
        XCTAssertGreaterThanOrEqual(reflections.count, 5)
        for reflection in reflections {
            let url = try XCTUnwrap(MediaLibrary.shared.url(for: reflection.filename))
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            XCTAssertGreaterThan(duration, 1, "Every supplied recording must have a usable duration")
            let audio = try await asset.loadTracks(withMediaType: .audio)
            XCTAssertEqual(audio.count, 1)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.maximumSize = CGSize(width: 160, height: 160)
            let image = try await generator.image(at: .zero)
            XCTAssertGreaterThan(image.image.width, 0, "Bundled videos must actually decode on iOS.")
        }
    }

    private func backgroundBrightness(_ image: UIImage) throws -> UInt8 {
        let cgImage = try XCTUnwrap(image.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        try pixel.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 1, height: 1,
                                                 bitsPerComponent: 8, bytesPerRow: 4,
                                                 space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cgImage, in: CGRect(x: -900, y: -100, width: image.size.width, height: image.size.height))
        }
        return pixel[0]
    }

    func testDailyFeedKeepsOwnerOrderAndExcludesAdjacentDaysAndNonFriends() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let calendar = JournalCalendar.calendar
        let day = calendar.date(from: DateComponents(year: 2026, month: 3, day: 8))!
        let late = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: day)!
        let nextDay = calendar.date(byAdding: .day, value: 1, to: day)!
        var seed = AppStore.loadSeed()
        seed.friendIDs = ["jiv"]
        seed.photos = [
            JournalPhoto(id: "mine-late", ownerID: "evan", filename: "", date: late, location: ""),
            JournalPhoto(id: "friend", ownerID: "jiv", filename: "", date: day, location: ""),
            JournalPhoto(id: "tomorrow", ownerID: "evan", filename: "", date: nextDay, location: ""),
            JournalPhoto(id: "mine-early", ownerID: "evan", filename: "", date: day, location: ""),
            JournalPhoto(id: "non-friend", ownerID: "erin", filename: "", date: day, location: "")
        ]
        let store = AppStore(persistenceURL: url, seed: seed)
        XCTAssertEqual(store.feedPeople(on: day).map(\.id), ["evan", "jiv"])
        XCTAssertEqual(store.feedPhotos(on: day).map(\.id), ["mine-early", "mine-late", "friend"])
        XCTAssertEqual(store.feedPhotos(on: nextDay).map(\.id), ["tomorrow"])
    }
}


@MainActor
final class OracleProfileTests: XCTestCase {
    private func store() -> AppStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return AppStore(persistenceURL: folder.appending(path: "state.json"), seed: AppStore.loadSeed())
    }

    func testLegacyProfilesDecodeWithoutContacts() throws {
        let data = Data(#"{"id":"a","name":"A","username":"a","avatar":"","homebase":""}"#.utf8)
        let person = try JSONDecoder().decode(Person.self, from: data)
        XCTAssertNil(person.instagram)
        XCTAssertNil(person.snapchat)
        XCTAssertNil(person.phoneNumber)
    }

    func testContactsAndAccountSelectionPersistWithoutChangingOtherPeopleOrMedia() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "state.json")
        let store = AppStore(persistenceURL: url, seed: AppStore.loadSeed())
        let photos = store.state.seed.photos
        let messages = store.state.seed.messages
        XCTAssertTrue(store.updateProfileContacts(instagram: " @evan ", snapchat: " evan-snap ", phoneNumber: " +1 555 0100 "))
        XCTAssertTrue(store.switchAccount(to: "matt"))
        XCTAssertEqual(store.me.id, "matt")
        XCTAssertNil(store.me.instagram)
        XCTAssertTrue(store.updateProfileContacts(instagram: "matt-ig", snapchat: "", phoneNumber: "5550101"))
        XCTAssertFalse(store.switchAccount(to: "missing"))
        XCTAssertEqual(store.me.id, "matt")
        XCTAssertEqual(store.state.seed.photos, photos)
        XCTAssertEqual(store.state.seed.messages, messages)
        XCTAssertFalse(store.friends.contains { $0.id == store.me.id })
        XCTAssertTrue(store.switchAccount(to: "evan"))
        XCTAssertEqual(store.me.instagram, "@evan")
        XCTAssertEqual(store.me.snapchat, "evan-snap")
        XCTAssertEqual(store.me.phoneNumber, "+1 555 0100")
        XCTAssertTrue(store.switchAccount(to: "matt"))
        let restored = AppStore(persistenceURL: url, seed: AppStore.loadSeed())
        XCTAssertEqual(restored.me.id, "matt")
        XCTAssertEqual(restored.me.instagram, "matt-ig")
        XCTAssertNil(restored.me.snapchat)
    }

    func testDailyRowsExcludePhotosRetainThemOnDiskAndHaveNoHistoryLimit() throws {
        let store = store()
        store.state.seed.photos = []
        let dates = (0..<45).map { JournalCalendar.calendar.date(byAdding: .day, value: -$0, to: store.displayDate)! }
        for (index, date) in dates.enumerated() {
            _ = store.addMedia(filename: "video-\(index).mp4", kind: .video, date: date)
        }
        _ = store.addMedia(filename: "audio.m4a", kind: .audio, date: dates[1])
        _ = store.addMedia(filename: "legacy.jpg", kind: .photo, date: dates[0])
        let days = store.recordingDays(for: store.me.id)
        XCTAssertEqual(days.count, 45)
        XCTAssertEqual(days[1].recordings.count, 2)
        XCTAssertTrue(days.allSatisfy { $0.recordings.allSatisfy { $0.kind != .photo } })
        XCTAssertEqual(store.state.seed.photos.count, 47)
        XCTAssertEqual(days.map(\.date), days.map(\.date).sorted(by: >))
        store.state.seed.photos = []
        XCTAssertEqual(store.recordingDays(for: store.me.id).count, 1, "Today still needs an add tile.")
        XCTAssertTrue(store.recordingDays(for: "matt").isEmpty)
    }

    func testImmediateAudioSaveIsPrivateIdempotentAndOwnedBySelectedAccount() throws {
        let store = store()
        let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: temporary) }
        var file: AVAudioFile? = try AVAudioFile(forWriting: temporary, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1
        ])
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file!.processingFormat, frameCapacity: 4_410))
        buffer.frameLength = 4_410
        if let samples = buffer.floatChannelData?[0] {
            for index in 0..<4_410 { samples[index] = sin(Float(index) * 0.06) * 0.1 }
        }
        try file?.write(from: buffer)
        file = nil
        let filename = try MediaLibrary.shared.storeAudio(temporary)
        let imported = try XCTUnwrap(MediaLibrary.shared.url(for: filename))
        defer { try? FileManager.default.removeItem(at: imported) }
        let date = store.displayDate
        let media = PublicationMedia(filename: filename, kind: .audio, date: date)
        XCTAssertTrue(store.switchAccount(to: "matt"))
        XCTAssertTrue(store.saveRecording(media, id: "oracle-test"))
        XCTAssertTrue(store.saveRecording(media, id: "oracle-test"))
        let id = "publication-oracle-test-0"
        XCTAssertEqual(store.state.seed.photos.filter { $0.id == id }.count, 1)
        XCTAssertEqual(store.photo(id)?.ownerID, "matt")
        XCTAssertEqual(store.photo(id)?.date, date)
        XCTAssertTrue(store.postContext(for: id)?.audience.isPrivate == true)
        XCTAssertFalse(store.postContext(for: id)?.includeInBook ?? true)
        XCTAssertTrue(store.state.tribe.drafts.isEmpty)
        XCTAssertTrue(store.switchAccount(to: "evan"))
        XCTAssertNil(store.photo(id))
        XCTAssertFalse(store.saveRecording(media, id: "oracle-test"))
        XCTAssertTrue(store.switchAccount(to: "matt"))
        XCTAssertNotNil(store.photo(id))
        XCTAssertFalse(store.saveRecording(PublicationMedia(filename: filename, kind: .photo, date: date), id: "photo"))
    }

    func testFailedPersistenceDoesNotSwitchAccountOrPartiallyChangeContacts() throws {
        let blocked = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data("file".utf8).write(to: blocked)
        defer { try? FileManager.default.removeItem(at: blocked) }
        let store = AppStore(persistenceURL: blocked.appending(path: "state.json"), seed: AppStore.loadSeed())
        XCTAssertFalse(store.switchAccount(to: "matt"))
        XCTAssertEqual(store.me.id, "evan")
        XCTAssertFalse(store.updateProfileContacts(instagram: "unsaved", snapchat: "", phoneNumber: ""))
        XCTAssertNil(store.me.instagram)
        XCTAssertNotNil(store.errorMessage)
    }

    func testDurationsUseMinutesAndSecondsWithoutInventingUnknownValues() {
        XCTAssertEqual(RecordingDuration.label(79.8), "01:19")
        XCTAssertEqual(RecordingDuration.label(3600), "60:00")
        XCTAssertEqual(RecordingDuration.label(0), "00:00")
        XCTAssertEqual(RecordingDuration.label(nil), "--:--")
        XCTAssertEqual(RecordingDuration.label(.infinity), "--:--")
        XCTAssertEqual(RecordingDuration.label(-1), "--:--")
    }
}
