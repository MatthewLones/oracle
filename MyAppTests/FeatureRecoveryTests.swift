import XCTest
@testable import MyApp

@MainActor
final class FeatureRecoveryTests: XCTestCase {
    private func context() -> PostContext {
        PostContext(purpose: .note, audience: .privateOnly, eventID: nil,
                    questionID: nil, questionText: nil, includeInBook: true,
                    bookRecipientIDs: [], discoveryEligible: false)
    }

    private func draft() -> PublicationDraft {
        PublicationDraft(id: "good-draft", items: [PublicationMedia(filename: "recording.mp4", kind: .video,
                                                                  date: Date(timeIntervalSince1970: 100))])
    }

    private func event() -> TribeEvent {
        TribeEvent(id: "good-event", hostID: "owner", title: "A gathering", startDate: Date(timeIntervalSince1970: 200))
    }

    private func encoder() -> JSONEncoder {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private func object(_ state: TribeState) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: encoder().encode(state)) as? [String: Any])
    }

    private func decode(_ object: [String: Any]) throws -> TribeState {
        try AppStore.decoder().decode(TribeState.self, from: JSONSerialization.data(withJSONObject: object))
    }

    func testMalformedPeersDoNotEraseValidPostsDraftsOrEvents() throws {
        var initial = TribeState()
        initial.posts["good-post"] = context(); initial.drafts = [draft()]; initial.events = [event()]
        var raw = try object(initial)
        let badPost: [String: Any] = ["purpose": "future-purpose", "future": ["keep": true]]
        var posts = try XCTUnwrap(raw["posts"] as? [String: Any]); posts["bad-post"] = badPost; raw["posts"] = posts
        let badDraft: [String: Any] = ["id": "future-draft", "newFormat": [1, 2, 3]]
        let badEvent: [String: Any] = ["id": "future-event", "kind": "unknown", "value": NSNull()]
        raw["drafts"] = [badDraft] + (try XCTUnwrap(raw["drafts"] as? [Any]))
        raw["events"] = (try XCTUnwrap(raw["events"] as? [Any])) + [badEvent]

        var recovered = try decode(raw)
        XCTAssertEqual(Set(recovered.posts.keys), ["good-post"])
        XCTAssertEqual(recovered.drafts.map(\.id), ["good-draft"])
        XCTAssertEqual(recovered.events.map(\.id), ["good-event"])
        for _ in 0..<3 {
            let encoded = try object(recovered)
            let encodedPosts = try XCTUnwrap(encoded["posts"] as? [String: Any])
            XCTAssertEqual(encodedPosts["bad-post"] as? NSDictionary, badPost as NSDictionary)
            let encodedDrafts = try XCTUnwrap(encoded["drafts"] as? [Any])
            let encodedEvents = try XCTUnwrap(encoded["events"] as? [Any])
            XCTAssertEqual(encodedDrafts.count, 2); XCTAssertEqual(encodedEvents.count, 2)
            XCTAssertEqual(encodedDrafts[0] as? NSDictionary, badDraft as NSDictionary)
            XCTAssertEqual(encodedEvents[1] as? NSDictionary, badEvent as NSDictionary)
            recovered = try decode(encoded)
        }
    }

    func testWrongCollectionTypesSurviveNewTypedWrites() throws {
        let bad: [String: Any] = ["posts": "future-post-store", "drafts": false,
                                  "events": ["future": "event-object"], "seededCatalogs": ["opaque": 7]]
        var recovered = try decode(bad)
        XCTAssertTrue(recovered.posts.isEmpty); XCTAssertTrue(recovered.drafts.isEmpty); XCTAssertTrue(recovered.events.isEmpty)
        recovered.posts["new"] = context(); recovered.drafts = [draft()]; recovered.events = [event()]
        recovered.seededCatalogs.insert("new-marker")
        let encoded = try object(recovered)
        let payload = try XCTUnwrap(encoded["__tribePreserved"] as? [String: Any])
        let fields = try XCTUnwrap(payload["fields"] as? NSDictionary)
        XCTAssertEqual(fields, bad as NSDictionary)
        let reloaded = try decode(encoded)
        XCTAssertEqual(reloaded.posts["new"], context())
        XCTAssertEqual(reloaded.drafts.map(\.id), ["good-draft"])
        XCTAssertEqual(reloaded.events.map(\.id), ["good-event"])
        XCTAssertTrue(reloaded.seededCatalogs.contains("new-marker"))
        XCTAssertEqual(reloaded.retainedFields, recovered.retainedFields)
    }

    func testUnknownFieldsAndLargeNumbersRoundTrip() throws {
        let input = Data(#"{"version":1,"future":{"big":9007199254740993,"array":[true,null,"keep"]}}"#.utf8)
        let decoded = try AppStore.decoder().decode(TribeState.self, from: input)
        let output = try encoder().encode(decoded)
        let reloaded = try XCTUnwrap(JSONSerialization.jsonObject(with: output) as? [String: Any])
        let future = try XCTUnwrap(reloaded["future"] as? [String: Any])
        XCTAssertEqual((future["big"] as? NSNumber)?.stringValue, "9007199254740993")
        XCTAssertEqual((future["array"] as? [Any])?.count, 3)
    }

    func testMalformedRootSurvivesUntilAndAfterNewFeatureWrite() throws {
        var decoded = try AppStore.decoder().decode(TribeState.self, from: Data(#""future-root""#.utf8))
        XCTAssertEqual(String(data: try encoder().encode(decoded), encoding: .utf8), #""future-root""#)
        decoded.posts["new"] = context()
        let encoded = try object(decoded)
        let payload = try XCTUnwrap(encoded["__tribePreserved"] as? [String: Any])
        XCTAssertEqual(payload["root"] as? String, "future-root")
        let reloaded = try decode(encoded)
        XCTAssertEqual(reloaded.posts["new"], context())
        XCTAssertEqual((try object(reloaded))["__tribePreserved"] as? NSDictionary, payload as NSDictionary)
    }

    func testReplacingUnreadablePostKeepsItsOriginalInRecovery() throws {
        let badPost: [String: Any] = ["future": "unreadable"]
        var decoded = try decode(["posts": ["same-id": badPost]])
        decoded.posts["same-id"] = context()
        let encoded = try object(decoded)
        let payload = try XCTUnwrap(encoded["__tribePreserved"] as? [String: Any])
        let shadowed = try XCTUnwrap(payload["shadowedPosts"] as? [String: Any])
        XCTAssertEqual(shadowed["same-id"] as? NSDictionary, badPost as NSDictionary)
        let reloaded = try decode(encoded)
        XCTAssertEqual(reloaded.posts["same-id"], context())
        XCTAssertEqual((try object(reloaded))["__tribePreserved"] as? NSDictionary, payload as NSDictionary)
    }
}
