import XCTest
@testable import MyApp

@MainActor
final class DiscoveryCirclesTests: XCTestCase {
    func testCircleMovesAndNamesSurviveReloadWithoutDuplicatingFriends() throws {
        let url = temporaryURL()
        let model = FriendCircles(persistenceURL: url)
        model.reconcile(friendIDs: ["tristan", "jiv", "juan"])
        let destination = try XCTUnwrap(model.create(name: "  Weekends  "))
        XCTAssertTrue(model.move("tristan", to: destination))
        model.rename(destination, to: "Outside")
        let restored = FriendCircles(persistenceURL: url)
        restored.reconcile(friendIDs: ["tristan", "jiv", "juan"])
        XCTAssertEqual(restored.circles.first { $0.id == destination }?.name, "Outside")
        XCTAssertEqual(restored.circles.first { $0.id == destination }?.memberIDs, ["tristan"])
        XCTAssertEqual(restored.circles.flatMap(\.memberIDs).filter { $0 == "tristan" }.count, 1)
        XCTAssertEqual(restored.circles.flatMap(\.memberIDs).filter { FriendCircles.sampleSeed($0) != nil }.count, 36)
    }

    func testInvalidMovesAndBlankNamesLeaveMembershipUnchanged() {
        let model = FriendCircles()
        let original = model.circles
        XCTAssertFalse(model.move("not-a-friend", to: "circle-2"))
        XCTAssertFalse(model.move("sample-animal-0", to: "missing"))
        XCTAssertFalse(model.move("sample-animal-0", to: "circle-1"))
        XCTAssertNil(model.create(name: " \n "))
        model.rename("circle-1", to: " ")
        XCTAssertEqual(model.circles, original)
    }

    func testMovingLastMemberLeavesReachableEmptyCircle() throws {
        let model = FriendCircles()
        let destination = try XCTUnwrap(model.create(name: "Empty circle"))
        XCTAssertTrue(model.move("sample-animal-0", to: destination))
        XCTAssertTrue(model.move("sample-animal-0", to: "circle-2"))
        XCTAssertEqual(model.circles.first { $0.id == destination }?.memberIDs, [])
    }

    func testOlderSidecarDefaultsMembersAndDeduplicatesIDs() throws {
        let url = temporaryURL()
        try Data(#"{"circles":[{"id":"a","name":"Saved","memberIDs":["tristan","tristan"]},{"id":"b"},{"id":"a","name":"Duplicate"}]}"#.utf8).write(to: url)
        let model = FriendCircles(persistenceURL: url)
        XCTAssertEqual(model.circles.count, 2)
        XCTAssertEqual(model.circles[0].memberIDs, ["tristan"])
        XCTAssertEqual(model.circles[1].name, "Circle")
        XCTAssertEqual(model.circles[1].memberIDs, [])
    }

    func testSampleMembershipIsStableAndCannotBeConfusedWithRealIDs() {
        let first = FriendCircles(), second = FriendCircles()
        XCTAssertEqual(first.circles, second.circles)
        XCTAssertNil(FriendCircles.sampleSeed("tristan"))
        XCTAssertNil(FriendCircles.sampleSeed("sample-animal--1"))
        XCTAssertNil(FriendCircles.sampleSeed("sample-animal-36"))
        XCTAssertEqual(FriendCircles.sampleSeed("sample-animal-21"), 21)
    }

    func testSwipeFeedbackBandsAreBoundedAndHaveOriginHysteresis() {
        var feedback = DiscoverySwipeFeedback()
        XCTAssertNil(feedback.update(distance: 6, threshold: 100, allowed: true))
        XCTAssertEqual(feedback.update(distance: -12, threshold: 100, allowed: true), 1)
        XCTAssertEqual(feedback.update(distance: -40, threshold: 100, allowed: true), 2)
        XCTAssertNil(feedback.update(distance: -35, threshold: 100, allowed: true))
        XCTAssertNil(feedback.update(distance: -40, threshold: 100, allowed: true))
        XCTAssertEqual(feedback.update(distance: -70, threshold: 100, allowed: true), 3)
        XCTAssertEqual(feedback.update(distance: -101, threshold: 100, allowed: true), 4)
        XCTAssertNil(feedback.update(distance: -500, threshold: 100, allowed: true))
        XCTAssertNil(feedback.update(distance: -3, threshold: 100, allowed: true))
        XCTAssertEqual(feedback.update(distance: -12, threshold: 100, allowed: true), 1)
        feedback.reset()
        XCTAssertNil(feedback.update(distance: 120, threshold: 100, allowed: false))
        XCTAssertEqual(feedback.peakBand, 0)
    }

    func testPileScatterIsStableWithCrispFrontAndDepthBlur() {
        let back = DiscoveryPilePose(seed: 4, layer: 0, count: 4)
        let middle = DiscoveryPilePose(seed: 5, layer: 1, count: 4)
        let front = DiscoveryPilePose(seed: 7, layer: 3, count: 4)
        XCTAssertEqual(back, DiscoveryPilePose(seed: 4, layer: 0, count: 4))
        XCTAssertGreaterThan(back.blur, middle.blur)
        XCTAssertEqual(front.blur, 0)
        XCTAssertNotEqual(back.x, middle.x)
        XCTAssertLessThan(abs(front.x), 0.06)
    }

    private func temporaryURL() -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appending(path: "circles.json")
    }
}
