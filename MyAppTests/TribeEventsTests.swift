import XCTest
@testable import MyApp

@MainActor
final class TribeEventsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(_ id: String, start: TimeInterval, end: TimeInterval? = nil, going: Set<String> = [], audience: Set<String> = ["viewer"]) -> TribeEvent {
        TribeEvent(id: id, hostID: "host", title: id, startDate: now.addingTimeInterval(start),
            endDate: end.map { now.addingTimeInterval($0) }, audience: PublicationAudience(recipientIDs: audience), goingIDs: going)
    }

    func testSectionsRespectTimeAttendanceAndPrivacy() {
        let events = [event("later", start: 200), event("next", start: 100, going: ["viewer"]),
                      event("ongoing", start: -100, end: 100, going: ["viewer"]),
                      event("attended", start: -300, going: ["viewer"]), event("missed", start: -200),
                      event("hidden", start: 50, going: ["viewer"], audience: ["somebody-else"])]
        XCTAssertEqual(EventSection.available.events(from: events, viewerID: "viewer", now: now).map(\.id), ["ongoing", "next", "later"])
        XCTAssertEqual(EventSection.going.events(from: events, viewerID: "viewer", now: now).map(\.id), ["ongoing", "next"])
        XCTAssertEqual(EventSection.past.events(from: events, viewerID: "viewer", now: now).map(\.id), ["attended"])
    }

    func testHostCanSeePrivateEventAndPastSortsNewestFirst() {
        let events = [event("older", start: -200, going: ["host"], audience: []), event("recent", start: -100, going: ["host"], audience: [])]
        XCTAssertEqual(EventSection.past.events(from: events, viewerID: "host", now: now).map(\.id), ["recent", "older"])
        XCTAssertTrue(EventSection.past.events(from: events, viewerID: "viewer", now: now).isEmpty)
    }

    func testHomeIncludesOvernightPlansUntilTheyEndAndKeepsEndedPlansInPast() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + "/state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: url)
        store.displayDate = now
        let overnight = TribeEvent(id: "overnight", hostID: store.me.id, title: "Overnight plan",
            startDate: now.addingTimeInterval(-86_400), endDate: now.addingTimeInterval(3600), goingIDs: [store.me.id])
        let ended = TribeEvent(id: "ended-today", hostID: store.me.id, title: "Earlier plan",
            startDate: now.addingTimeInterval(-3600), endDate: now.addingTimeInterval(-60), goingIDs: [store.me.id])
        XCTAssertTrue(store.saveEvent(overnight))
        XCTAssertTrue(store.saveEvent(ended))
        XCTAssertEqual(store.homeFeed(selectedDates: [:]).compactMap(\.event?.id), [overnight.id])
        XCTAssertEqual(EventSection.past.events(from: store.visibleEvents, viewerID: store.me.id, now: now).map(\.id), [ended.id])
        store.refreshDisplayDate(now: now.addingTimeInterval(7200))
        XCTAssertTrue(store.homeFeed(selectedDates: [:]).compactMap(\.event).isEmpty)
        XCTAssertEqual(store.state.tribe.events.count, 2, "Removing an ended plan from Home must retain its memories.")
    }

    func testSampleSeedingIsAdditiveAndDoesNotDuplicateOrResetAttendance() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + "/state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: url)
        store.displayDate = now
        let own = TribeEvent(hostID: store.me.id, title: "Keep my plan", startDate: now.addingTimeInterval(600))
        XCTAssertTrue(store.saveEvent(own))
        let posts = store.state.seed.photos
        XCTAssertTrue(store.seedDemoEventsIfNeeded())
        XCTAssertEqual(store.state.tribe.events.count, 4)
        XCTAssertEqual(store.state.seed.photos, posts)
        XCTAssertTrue(store.setAttendance(eventID: "tribe-event-demo-lakeside", going: false))
        XCTAssertTrue(store.seedDemoEventsIfNeeded())
        XCTAssertEqual(store.state.tribe.events.count, 4)
        XCTAssertTrue(try XCTUnwrap(store.event("tribe-event-demo-lakeside")).notGoingIDs.contains(store.me.id))
        let restored = AppStore(persistenceURL: url)
        XCTAssertTrue(restored.seedDemoEventsIfNeeded())
        XCTAssertEqual(restored.state.tribe.events.count, 4)
        XCTAssertNotNil(restored.event(own.id))
    }

    func testAttendanceCanBeChangedAndClearedWithoutDuplicates() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + "/state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: url)
        let own = TribeEvent(hostID: store.me.id, title: "Dinner", startDate: now)
        XCTAssertTrue(store.saveEvent(own))
        XCTAssertTrue(store.setAttendance(eventID: own.id, going: true))
        XCTAssertTrue(store.setAttendance(eventID: own.id, going: true))
        XCTAssertEqual(try XCTUnwrap(store.event(own.id)).goingIDs, [store.me.id])
        XCTAssertTrue(store.setAttendance(eventID: own.id, going: false))
        XCTAssertTrue(try XCTUnwrap(store.event(own.id)).goingIDs.isEmpty)
        XCTAssertEqual(try XCTUnwrap(store.event(own.id)).notGoingIDs, [store.me.id])
        XCTAssertTrue(store.setAttendance(eventID: own.id, going: nil))
        XCTAssertTrue(try XCTUnwrap(store.event(own.id)).notGoingIDs.isEmpty)
        XCTAssertFalse(store.setAttendance(eventID: "missing", going: true))
    }

    func testAgentPayloadKeepsStableIdentityAndStructuredFields() throws {
        var source = event("trip", start: 100, going: ["viewer"])
        source.placeName = "Waterfront"
        source.latitude = 44.22; source.longitude = -76.48
        source.integrationReferences = ["external-plan": "proposal-123"]
        let data = try EventPresentation.agentPayload(source)
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let restored = try decoder.decode(TribeEvent.self, from: data)
        XCTAssertEqual(restored, source)
        XCTAssertEqual(restored.integrationReferences["external-plan"], "proposal-123")
    }
}
