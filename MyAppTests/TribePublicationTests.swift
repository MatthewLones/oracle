import XCTest
@testable import MyApp

@MainActor
final class TribePublicationTests: XCTestCase {
    private func makeStore() -> AppStore {
        AppStore(persistenceURL: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + "/journal.json"))
    }

    func testSharedClockAdvancesCaptureDayAndReflectionEligibilityAcrossMidnight() throws {
        let store = makeStore()
        let firstDay = ISO8601DateFormatter().date(from: "2030-02-04T17:00:00Z")!
        let nextDay = JournalCalendar.calendar.date(byAdding: .day, value: 1, to: firstDay)!
        let source = try XCTUnwrap(store.state.seed.photos.first(where: { $0.kind == .video }))
        let draft = PublicationDraft(items: [PublicationMedia(filename: source.filename, kind: .video, date: firstDay)], purpose: .dailyReflection)
        XCTAssertTrue(store.saveDraft(draft))
        XCTAssertTrue(store.publish(draft: draft, options: PublicationOptions(audience: .privateOnly)))
        store.refreshDisplayDate(now: firstDay)
        XCTAssertTrue(store.hasDailyReflection(on: store.displayDate))
        store.refreshDisplayDate(now: nextDay)
        XCTAssertEqual(store.displayDate, nextDay)
        XCTAssertFalse(store.hasDailyReflection(on: store.displayDate), "A prior day's reflection must not qualify for the new capture day.")
        XCTAssertTrue(store.hasDailyReflection(on: firstDay), "Advancing the shared clock must retain the saved reflection.")
    }

    func testOldJournalWithoutTribeFieldRemainsReadable() throws {
        let state = LocalState(seed: AppStore.loadSeed())
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(state)) as? [String: Any])
        json.removeValue(forKey: "tribe")
        let decoded = try AppStore.decoder().decode(LocalState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded.seed.photos, state.seed.photos)
        XCTAssertTrue(decoded.tribe.posts.isEmpty)
    }

    func testMalformedOptionalFeatureDoesNotResetJournal() throws {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let state = LocalState(seed: AppStore.loadSeed())
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(state)) as? [String: Any])
        json["tribe"] = ["events": "future-data", "posts": 42]
        let decoded = try AppStore.decoder().decode(LocalState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded.seed.photos, state.seed.photos)
        XCTAssertTrue(decoded.tribe.events.isEmpty)
    }

    func testDraftDoesNotPublishAndPrivateNoteDoesNotUnlockReflection() throws {
        let store = makeStore()
        let source = try XCTUnwrap(store.state.seed.photos.first(where: { $0.kind == .video }))
        let today = Date()
        let ownerID = store.me.id
        store.state.seed.photos.removeAll { $0.ownerID == ownerID && JournalCalendar.calendar.isDate($0.date, inSameDayAs: today) }
        let count = store.state.seed.photos.count
        let draft = PublicationDraft(items: [PublicationMedia(filename: source.filename, kind: source.kind, date: today)], purpose: .note)
        XCTAssertTrue(store.saveDraft(draft))
        XCTAssertEqual(store.state.seed.photos.count, count)
        XCTAssertFalse(store.hasDailyReflection(on: today))
        XCTAssertTrue(store.publish(draft: draft, options: PublicationOptions(purpose: .note)))
        XCTAssertEqual(store.state.seed.photos.count, count + 1)
        XCTAssertFalse(store.hasDailyReflection(on: today))
        XCTAssertTrue(store.state.tribe.drafts.isEmpty)
        XCTAssertTrue(store.publish(draft: draft, options: PublicationOptions(purpose: .note)))
        XCTAssertEqual(store.state.seed.photos.count, count + 1, "A repeated commit must not duplicate a post")
        let post = try XCTUnwrap(store.state.seed.photos.last)
        XCTAssertTrue(store.canView(post))
        XCTAssertFalse(store.canView(post, viewerID: "jiv"))
    }

    func testPrivateReflectionUnlocksAndBookCannotExceedAudience() throws {
        let store = makeStore()
        let source = try XCTUnwrap(store.state.seed.photos.first(where: { $0.kind == .video }))
        let draft = PublicationDraft(items: [PublicationMedia(filename: source.filename, kind: .photo, date: Date())])
        var options = PublicationOptions()
        options.audience = PublicationAudience(recipientIDs: ["jiv"])
        options.bookRecipientIDs = ["jiv", "juan"]
        XCTAssertTrue(store.publish(draft: draft, options: options))
        let post = try XCTUnwrap(store.state.seed.photos.last)
        XCTAssertTrue(store.hasDailyReflection(on: Date()))
        XCTAssertTrue(store.bookPhotos(for: store.me.id, viewerID: "jiv").contains(post))
        XCTAssertFalse(store.bookPhotos(for: store.me.id, viewerID: "juan").contains(post))
        XCTAssertFalse(try XCTUnwrap(store.postContext(for: post.id)).discoveryEligible)
    }

    func testEventPostVisibilityIsIntersectionAndAttendancePersists() throws {
        let store = makeStore()
        var event = TribeEvent(hostID: store.me.id, title: "Dinner", startDate: Date().addingTimeInterval(3600))
        event.audience = PublicationAudience(recipientIDs: ["jiv", "juan"])
        XCTAssertTrue(store.saveEvent(event))
        XCTAssertTrue(store.setAttendance(eventID: event.id, going: true))
        XCTAssertTrue(try XCTUnwrap(store.event(event.id)).goingIDs.contains(store.me.id))
        let source = try XCTUnwrap(store.state.seed.photos.first(where: { $0.kind == .video }))
        let draft = PublicationDraft(items: [PublicationMedia(filename: source.filename, kind: .photo, date: Date())], purpose: .note)
        XCTAssertTrue(store.publish(draft: draft, options: PublicationOptions(purpose: .note, eventID: event.id)))
        XCTAssertEqual(store.eventPosts(event.id).count, 1)
        XCTAssertFalse(store.canView(try XCTUnwrap(store.eventPosts(event.id).first), viewerID: "juan"))
    }

    func testFailedCommitKeepsDraftAndDoesNotChangeJournal() throws {
        let store = makeStore()
        let source = try XCTUnwrap(store.state.seed.photos.first(where: { $0.kind == .video }))
        let draft = PublicationDraft(items: [PublicationMedia(filename: source.filename, kind: source.kind, date: Date())])
        XCTAssertTrue(store.saveDraft(draft))
        let count = store.state.seed.photos.count
        // Invalid event data is rejected before either an event or post is added.
        XCTAssertFalse(store.publish(draft: draft, options: PublicationOptions(purpose: .eventProposal)))
        XCTAssertEqual(store.state.seed.photos.count, count)
        XCTAssertEqual(store.state.tribe.drafts.map(\.id), [draft.id])
    }

    func testRestrictedSourceLookupAndMessageCannotBypassAudience() throws {
        let store = makeStore()
        let source = try XCTUnwrap(store.state.seed.photos.first(where: { $0.kind == .video }))
        let draft = PublicationDraft(items: [PublicationMedia(filename: source.filename, kind: .video, date: Date())], purpose: .note)
        XCTAssertTrue(store.publish(draft: draft, options: PublicationOptions(purpose: .note)))
        let saved = try XCTUnwrap(store.state.seed.photos.last)
        let before = store.state.seed.messages.count
        XCTAssertNil(store.sendMessage("A reference", to: "jiv", photoID: saved.id))
        XCTAssertEqual(store.state.seed.messages.count, before)
        var restricted = saved
        restricted.id = "publication-restricted-from-friend"; restricted.ownerID = "jiv"
        store.state.seed.photos.append(restricted)
        store.state.tribe.posts[restricted.id] = PostContext(purpose: .note, audience: .privateOnly,
            eventID: nil, questionID: nil, questionText: nil, includeInBook: true, bookRecipientIDs: [], discoveryEligible: false)
        XCTAssertNil(store.photo(restricted.id), "Shared source lookup must enforce the current viewer's permission")
        XCTAssertFalse(store.photos(for: "jiv").contains(restricted))
    }
}
