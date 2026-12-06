import XCTest
@testable import MyApp

@MainActor
final class TribePublishingTests: XCTestCase {
    func testNewCatalogPeopleGetVariedLevelsWithoutReassigningExistingFriends() {
        let tribes = FriendCircles()
        tribes.reconcile(friendIDs: ["brett", "justin", "liam", "matt", "sophie", "talia"])
        XCTAssertEqual(tribes.mainTier(for: "brett")?.id, "circle-1")
        XCTAssertEqual(tribes.mainTier(for: "justin")?.id, "circle-2")
        XCTAssertEqual(tribes.mainTier(for: "liam")?.id, "circle-3")
        XCTAssertTrue(tribes.move("brett", to: "circle-3"))
        tribes.reconcile(friendIDs: ["brett", "justin", "liam", "matt", "sophie", "talia", "brett"])
        XCTAssertEqual(tribes.mainTier(for: "brett")?.id, "circle-3")
        XCTAssertEqual(tribes.mainTribes.flatMap(\.memberIDs).filter { $0 == "brett" }.count, 1)
    }

    func testMainAudienceIncludesOnlyBoundaryAndCloserLevels() {
        let tribes = FriendCircles()
        for (id, count) in [("circle-1", 12), ("circle-2", 24), ("circle-3", 36)] {
            let audience = tribes.resolvedAudience(mainTierID: id, groupIDs: [])
            XCTAssertEqual(audience.recipientIDs.count, count)
            XCTAssertEqual(audience.mainTierID, id)
        }
        XCTAssertTrue(tribes.resolvedAudience(mainTierID: nil, groupIDs: []).isPrivate)
        XCTAssertTrue(tribes.resolvedAudience(mainTierID: "missing", groupIDs: ["missing"]).isPrivate)
    }

    func testGroupsOverlapMainLevelsAndEachOtherWithoutWideningGroupOnlyAudience() throws {
        let tribes = FriendCircles()
        let bowling = try XCTUnwrap(tribes.create(name: "Bowling", kind: .group))
        let hiking = try XCTUnwrap(tribes.create(name: "Hiking", kind: .group))
        XCTAssertTrue(tribes.move("sample-animal-0", to: bowling))
        XCTAssertTrue(tribes.move("sample-animal-30", to: bowling))
        XCTAssertTrue(tribes.move("sample-animal-0", to: hiking))
        XCTAssertEqual(tribes.mainTier(for: "sample-animal-0")?.id, "circle-1")
        XCTAssertEqual(tribes.resolvedAudience(mainTierID: nil, groupIDs: [bowling]).recipientIDs,
                       ["sample-animal-0", "sample-animal-30"])
        XCTAssertEqual(tribes.resolvedAudience(mainTierID: "circle-1", groupIDs: [bowling, hiking]).recipientIDs.count, 13)
    }

    func testMovingMainLevelPreservesIndependentMembershipAndOldAudienceSnapshot() throws {
        let tribes = FriendCircles()
        let group = try XCTUnwrap(tribes.create(name: "Club", kind: .group))
        XCTAssertTrue(tribes.move("sample-animal-0", to: group))
        let savedAudience = tribes.resolvedAudience(mainTierID: "circle-1", groupIDs: [])
        XCTAssertTrue(tribes.move("sample-animal-0", to: "circle-3"))
        XCTAssertEqual(tribes.mainTribes.flatMap(\.memberIDs).filter { $0 == "sample-animal-0" }.count, 1)
        XCTAssertTrue(tribes.groups.first?.memberIDs.contains("sample-animal-0") == true)
        XCTAssertTrue(savedAudience.recipientIDs.contains("sample-animal-0"))
        XCTAssertFalse(tribes.resolvedAudience(mainTierID: "circle-1", groupIDs: []).recipientIDs.contains("sample-animal-0"))
    }

    func testVisualReorderDoesNotRedefineCloseness() {
        let tribes = FriendCircles()
        let before = tribes.resolvedAudience(mainTierID: "circle-2", groupIDs: [])
        XCTAssertTrue(tribes.reorder("circle-3", by: -2))
        XCTAssertEqual(tribes.circles.first?.id, "circle-3")
        XCTAssertEqual(tribes.mainTribes.map(\.id), ["circle-1", "circle-2", "circle-3"])
        XCTAssertEqual(tribes.resolvedAudience(mainTierID: "circle-2", groupIDs: []), before)
    }

    func testLegacyNamesAndMembershipMigrateAndNewGroupOverlapSurvivesReload() throws {
        let url = try temporaryURL()
        try Data(#"{"circles":[{"id":"close","name":"My people","memberIDs":["a","b"]},{"id":"wide","name":"Weekend","memberIDs":["c"]}]}"#.utf8).write(to: url)
        let tribes = FriendCircles(persistenceURL: url)
        XCTAssertEqual(tribes.mainTribes.map(\.name), ["My people", "Weekend"])
        let group = try XCTUnwrap(tribes.create(name: "Shared club", kind: .group))
        XCTAssertTrue(tribes.move("a", to: group))
        let restored = FriendCircles(persistenceURL: url)
        XCTAssertEqual(restored.mainTier(for: "a")?.id, "close")
        XCTAssertEqual(restored.groups.first?.memberIDs, ["a"])
        XCTAssertEqual(restored.resolvedAudience(mainTierID: "wide", groupIDs: [group]).recipientIDs, ["a", "b", "c"])
    }

    func testEmptyDeletionIsPersistentAndDoesNotReseedDeletedSections() throws {
        let url = try temporaryURL()
        try Data(#"{"circles":[{"id":"empty","name":"Empty","memberIDs":[]}]}"#.utf8).write(to: url)
        let tribes = FriendCircles(persistenceURL: url)
        XCTAssertTrue(tribes.deleteIfEmpty("empty"))
        XCTAssertTrue(FriendCircles(persistenceURL: url).circles.isEmpty)
        tribes.reconcile(friendIDs: ["new-friend"])
        XCTAssertEqual(tribes.mainTribes.flatMap(\.memberIDs), ["new-friend"])
        XCTAssertFalse(tribes.deleteIfEmpty(try XCTUnwrap(tribes.mainTribes.first).id))
    }

    func testUnreadableOriginalIsNeverOverwrittenByFallbackChanges() throws {
        let url = try temporaryURL()
        let original = Data("saved but unsupported".utf8)
        try original.write(to: url)
        let tribes = FriendCircles(persistenceURL: url)
        XCTAssertNotNil(tribes.persistenceError)
        XCTAssertNil(tribes.create(name: "Must not overwrite"))
        tribes.reconcile(friendIDs: ["new-friend"])
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testFailedPersistenceDoesNotApplyMembershipChangesInMemory() throws {
        let url = try temporaryURL()
        try Data("not a directory".utf8).write(to: url)
        let impossibleFile = url.appending(path: "tribes.json")
        let tribes = FriendCircles(persistenceURL: impossibleFile)
        let original = tribes.circles
        XCTAssertFalse(tribes.move("sample-animal-0", to: "circle-2"))
        XCTAssertEqual(tribes.circles, original)
        XCTAssertNotNil(tribes.persistenceError)
    }

    private func temporaryURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appending(path: "tribes.json")
    }
}
