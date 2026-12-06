import XCTest
@testable import MyApp

@MainActor
final class DiscoveryTests: XCTestCase {
    func testReadyAndPendingQueuesPartitionOffersWithoutDuplicates() {
        let model = DiscoveryModel()
        XCTAssertEqual(model.readyEntries.map(\.id), ["demo-0", "demo-1", "demo-4"])
        XCTAssertEqual(model.pending(outgoing: true).map(\.id), ["demo-2", "demo-3"])
        XCTAssertEqual(model.pending(outgoing: false).map(\.id), ["demo-5", "demo-6", "demo-7"])
        let queues = [model.readyEntries, model.pending(outgoing: true), model.pending(outgoing: false)]
        XCTAssertEqual(Set(queues.flatMap { $0.map(\.id) }).count, model.entries.count)
        XCTAssertTrue(model.readyEntries.allSatisfy(\.isReady))
        XCTAssertTrue(model.pending(outgoing: true).allSatisfy { !$0.isReady && $0.initiatedByMe })
        XCTAssertTrue(model.pending(outgoing: false).allSatisfy { !$0.isReady && !$0.initiatedByMe })
    }

    func testFindingSomeoneKeepsThemAnonymousUntilBothApprove() {
        let model = DiscoveryModel()
        let id = model.discover(scope: .city, detail: "Someone to golf with")
        let entry = model.entry(id)!
        XCTAssertEqual(entry.scope, .city)
        XCTAssertEqual(entry.detail, "Someone to golf with")
        XCTAssertTrue(entry.approvedByMe)
        XCTAssertFalse(entry.approvedByThem)
        XCTAssertFalse(entry.isReady)
        XCTAssertFalse(entry.revealed)
        model.reveal(id)
        XCTAssertFalse(model.entry(id)!.revealed)
    }

    func testDiscoveryKeepsConversationPreferences() {
        let model = DiscoveryModel()
        let preferences = DiscoveryPreferences(ageRange: .twentyFiveToThirtyFour, gender: .women)
        let id = model.discover(scope: .anywhere, detail: "Coffee and golf", preferences: preferences)
        XCTAssertEqual(model.entry(id)?.preferences, preferences)
        XCTAssertEqual(model.entry(id)?.scope, .anywhere)
        XCTAssertEqual(model.entry(id)?.detail, "Coffee and golf")
        XCTAssertFalse(model.entry(id)!.revealed)
    }

    func testIncomingApprovalChangesReadinessAndRevealIndependently() {
        let model = DiscoveryModel()
        let id = "demo-5"
        XCTAssertFalse(model.entry(id)!.isReady)
        model.approve(id)
        XCTAssertTrue(model.entry(id)!.isReady)
        XCTAssertFalse(model.entry(id)!.revealed)
        model.reveal(id)
        XCTAssertTrue(model.entry(id)!.revealed)
        XCTAssertFalse(model.pending(outgoing: false).contains { $0.id == id })
        XCTAssertTrue(model.readyEntries.first { $0.id == id }!.revealed)
    }
    func testIndependentDemographicAndLocationFiltersHaveRepresentativeCandidates() {
        let model = DiscoveryModel()
        model.options.location = .city
        model.options.preferences.gender = .men
        XCTAssertFalse(model.availableCandidates.isEmpty)
        XCTAssertTrue(model.availableCandidates.allSatisfy { $0.gender == .men && $0.location == .city })
        model.options.preferences.ageRange = .twentyFiveToThirtyFour
        XCTAssertFalse(model.availableCandidates.isEmpty)
        XCTAssertTrue(model.availableCandidates.allSatisfy { (25...34).contains($0.age) })
        model.options.preferences.ageRange = .any
        model.options.preferences.gender = .women
        XCTAssertFalse(model.availableCandidates.isEmpty)
        XCTAssertTrue(model.availableCandidates.allSatisfy { $0.gender == .women && $0.location == .city })
    }

    func testPassAndRequestStayExcludedAfterReload() throws {
        let url = temporaryURL()
        let model = DiscoveryModel(persistenceURL: url)
        let candidates = model.availableCandidates
        XCTAssertGreaterThan(candidates.count, 1)
        let passed = candidates[0], requested = candidates[1]
        model.pass(passed)
        model.prompt = "Coffee and a round of golf"
        let requestID = try XCTUnwrap(model.reachOut(to: requested))
        XCTAssertNil(model.reachOut(to: requested))
        XCTAssertNil(model.reachOut(to: passed))
        let restored = DiscoveryModel(persistenceURL: url)
        XCTAssertTrue(restored.passedCandidateIDs.contains(passed.id))
        XCTAssertFalse(restored.availableCandidates.contains { $0.id == passed.id || $0.id == requested.id })
        XCTAssertEqual(restored.entry(requestID)?.detail, "Coffee and a round of golf")
        restored.prompt = "A new prompt"
        XCTAssertFalse(restored.availableCandidates.contains { $0.id == passed.id })
    }

    func testIncomingAndOutgoingActionsAreDirectionRestricted() {
        let model = DiscoveryModel()
        model.approve("demo-2")
        XCTAssertFalse(model.entry("demo-2")!.isReady)
        model.decline("demo-2")
        XCTAssertEqual(model.entry("demo-2")?.disposition, .pending)
        model.revoke("demo-2")
        XCTAssertEqual(model.entry("demo-2")?.disposition, .revoked)
        XCTAssertFalse(model.pending(outgoing: true).contains { $0.id == "demo-2" })
        model.revoke("demo-5")
        XCTAssertEqual(model.entry("demo-5")?.disposition, .pending)
        model.decline("demo-5")
        XCTAssertEqual(model.entry("demo-5")?.disposition, .declined)
        model.revoke("demo-0")
        XCTAssertTrue(model.entry("demo-0")!.isReady)
    }

    func testMatchAnnouncementAndTwoViewingExpiryPersist() throws {
        let url = temporaryURL()
        let model = DiscoveryModel(persistenceURL: url)
        let match = try XCTUnwrap(model.claimNewReadyMatch())
        model.reveal(match.id)
        XCTAssertEqual(model.entry(match.id)?.viewings, 1)
        XCTAssertTrue(model.readyEntries.contains { $0.id == match.id })
        let restored = DiscoveryModel(persistenceURL: url)
        XCTAssertTrue(restored.notifiedMatchIDs.contains(match.id))
        XCTAssertNotEqual(restored.claimNewReadyMatch()?.id, match.id)
        restored.recordViewing(match.id)
        XCTAssertEqual(restored.entry(match.id)?.viewings, 2)
        XCTAssertFalse(restored.readyEntries.contains { $0.id == match.id })
        XCTAssertFalse(DiscoveryModel(persistenceURL: url).readyEntries.contains { $0.id == match.id })
        XCTAssertTrue(restored.pending(outgoing: true).contains { $0.id == "demo-2" })
    }

    func testOlderSidecarDefaultsMissingAndUnknownOptionalFields() throws {
        let url = temporaryURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = Data(#"{"entries":[{"id":"saved","seed":9,"initiatedByMe":true,"approvedByMe":true,"approvedByThem":false,"preferences":{"ageRange":"future-age"}}],"passed":["candidate-12"],"options":{"degree":"future-degree"}}"#.utf8)
        try data.write(to: url)
        let model = DiscoveryModel(persistenceURL: url)
        XCTAssertEqual(model.entries.count, 8)
        XCTAssertEqual(model.entry("saved")?.preferences.ageRange, .any)
        XCTAssertEqual(model.options.degree, .friendsOfFriends)
        XCTAssertEqual(model.options.location, .city)
        XCTAssertTrue(model.passedCandidateIDs.contains("candidate-12"))
    }

    func testDemoTopUpPreservesConsumedRequestsAndRunsOnlyOnce() throws {
        let url = temporaryURL()
        let original = DiscoveryModel(persistenceURL: url)
        original.prompt = "Keep this prompt"
        original.options.location = .province
        original.pass(try XCTUnwrap(original.availableCandidates.first))
        for entry in original.entries {
            if entry.isReady { original.reveal(entry.id); original.recordViewing(entry.id) }
            else if entry.initiatedByMe { original.revoke(entry.id) }
            else { original.decline(entry.id) }
        }
        XCTAssertTrue(original.pending(outgoing: true).isEmpty)
        XCTAssertTrue(original.pending(outgoing: false).isEmpty)
        let history = original.entries
        // Simulate the existing installed sidecar, before the top-up marker.
        var snapshot = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        snapshot.removeValue(forKey: "demoSeedVersion")
        try JSONSerialization.data(withJSONObject: snapshot).write(to: url)

        let upgraded = DiscoveryModel(persistenceURL: url)
        XCTAssertEqual(Array(upgraded.entries.prefix(history.count)), history)
        XCTAssertEqual(upgraded.passedCandidateIDs, original.passedCandidateIDs)
        XCTAssertEqual(upgraded.options, original.options)
        XCTAssertEqual(upgraded.prompt, original.prompt)
        for outgoing in [false, true] {
            let offers = upgraded.pending(outgoing: outgoing) + upgraded.readyEntries.filter { $0.initiatedByMe == outgoing }
            XCTAssertEqual(offers.count, 4)
            XCTAssertTrue(offers.contains(where: \.isReady))
            XCTAssertTrue(offers.contains { !$0.isReady })
            XCTAssertTrue(offers.allSatisfy { !history.map(\.id).contains($0.id) })
        }
        let restored = DiscoveryModel(persistenceURL: url)
        XCTAssertEqual(restored.entries, upgraded.entries, "Reopening must not duplicate the seed offers.")
    }

    func testFreshSearchWorksAfterExhaustionAndKeepsPreviousDecisions() throws {
        let url = temporaryURL()
        let model = DiscoveryModel(persistenceURL: url)
        model.beginSearch()
        let first = try XCTUnwrap(model.availableCandidates.first)
        let requestID = try XCTUnwrap(model.reachOut(to: first))
        var previousIDs: Set<String> = [first.id]
        while let candidate = model.availableCandidates.first {
            previousIDs.insert(candidate.id)
            model.pass(candidate)
        }
        XCTAssertTrue(model.availableCandidates.isEmpty)
        let decisions = model.passedCandidateIDs
        let request = model.entry(requestID)
        model.beginSearch()
        XCTAssertFalse(model.availableCandidates.isEmpty)
        XCTAssertTrue(previousIDs.isDisjoint(with: model.availableCandidates.map(\.id)))
        XCTAssertNotEqual(model.availableCandidates.first?.seed, first.seed)
        XCTAssertEqual(model.passedCandidateIDs, decisions)
        XCTAssertEqual(model.entry(requestID), request)
        let restored = DiscoveryModel(persistenceURL: url)
        restored.beginSearch()
        XCTAssertFalse(restored.availableCandidates.isEmpty)
        XCTAssertTrue(previousIDs.isDisjoint(with: restored.availableCandidates.map(\.id)))
        XCTAssertEqual(restored.entry(requestID), request)
        XCTAssertEqual(restored.passedCandidateIDs, decisions)
    }

    func testEveryFilterCombinationHasCandidatesInFreshDemoSearches() {
        let model = DiscoveryModel()
        for age in DiscoveryAgeRange.allCases {
            for gender in DiscoveryGender.allCases {
                for degree in DiscoveryDegree.allCases {
                    for location in DiscoveryScope.locations {
                        model.options.preferences = .init(ageRange: age, gender: gender)
                        model.options.degree = degree
                        model.options.location = location
                        model.beginSearch()
                        let candidates = model.availableCandidates
                        XCTAssertFalse(candidates.isEmpty, "\(age), \(gender), \(degree), \(location)")
                        XCTAssertLessThanOrEqual(candidates.count, 12)
                        XCTAssertTrue(candidates.allSatisfy { age.contains($0.age) })
                        XCTAssertTrue(candidates.allSatisfy { gender == .anyone || $0.gender == gender })
                        XCTAssertTrue(candidates.allSatisfy { degree == .anyone || $0.isFriendOfFriend })
                        XCTAssertTrue(candidates.allSatisfy { location == .anywhere || $0.location == .city || (location == .province && $0.location == .province) })
                    }
                }
            }
        }
    }

    func testApprovingMovesOnlyThatOfferIntoReadyQueueAndPersists() throws {
        let url = temporaryURL()
        let model = DiscoveryModel(persistenceURL: url)
        let before = model.entries
        model.approve("demo-5")
        XCTAssertFalse(model.pending(outgoing: false).contains { $0.id == "demo-5" })
        XCTAssertTrue(model.readyEntries.contains { $0.id == "demo-5" })
        XCTAssertEqual(model.entries.count, before.count)
        XCTAssertEqual(model.entries.filter { $0.id != "demo-5" }, before.filter { $0.id != "demo-5" })
        let restored = DiscoveryModel(persistenceURL: url)
        XCTAssertEqual(restored.readyEntries, model.readyEntries)
        XCTAssertFalse(restored.pending(outgoing: true).contains { $0.isReady })
    }

    private func temporaryURL() -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appending(path: "discovery.json")
    }

}
