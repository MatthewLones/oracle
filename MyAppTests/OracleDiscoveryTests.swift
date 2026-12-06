import XCTest
@testable import MyApp

@MainActor
final class OracleDiscoveryTests: XCTestCase {

    func testEveryUnrevealedFoundCardCanBeDeclinedIncludingMutualOutgoingApprovals() throws {
        let url = temporaryURL()
        let model = DiscoveryModel(persistenceURL: url)
        let found = model.foundEntries
        XCTAssertTrue(found.contains { $0.isReady && $0.initiatedByMe })
        for entry in found { model.decline(entry.id) }
        XCTAssertTrue(model.foundEntries.isEmpty)
        let restored = DiscoveryModel(persistenceURL: url)
        for entry in found { XCTAssertEqual(restored.entry(entry.id)?.disposition, .declined) }
    }
    func testSpokenSearchTransfersRecordingBeforeAwaitingTranscriptionAndCancelsCleanly() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".m4a")
        try Data().write(to: file)
        let voice = OracleVoiceInput(transcriber: { _ in "Someone for a lake walk" })
        voice.audio.recordingURL = file; voice.audio.duration = 2; voice.audio.isRecording = true
        XCTAssertTrue(voice.prepareToFinish()); XCTAssertFalse(voice.audio.isRecording)
        let model = DiscoveryModel()
        model.beginSpokenSearch(voice)
        XCTAssertEqual(model.oracleStage, .thinking); XCTAssertTrue(model.pendingVoice === voice)
        let submitted = await model.finishSpokenSearch(); XCTAssertTrue(submitted)
        XCTAssertEqual(model.oracleSubmittedQuery, "Someone for a lake walk")
        XCTAssertEqual(model.oracleStage, .thinking)
        model.finishOracleSearch(); XCTAssertEqual(model.oracleStage, .results)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
    func testReviewConservativelyCleansVoiceWithoutChangingMeaning() {
        XCTAssertEqual(OracleQueryCleaner.clean("  um, uh, someone  who likes walks but not running  "),
                       "Someone who likes walks but not running")
        XCTAssertEqual(OracleQueryCleaner.clean("I like quiet evenings, not loud bars."),
                       "I like quiet evenings, not loud bars.")
        let model = DiscoveryModel()
        model.prompt = " \n "
        model.reviewOracleQuery()
        XCTAssertEqual(model.oracleStage, .compose)
        XCTAssertFalse(model.submitOracleQuery())
        model.prompt = "  uh, coffee  and books "
        model.reviewOracleQuery()
        XCTAssertEqual(model.prompt, "Coffee and books")
        XCTAssertEqual(model.oracleStage, .review)
    }

    func testUnfinishedVoiceQueryAndContextSurviveReload() {
        let url = temporaryURL()
        let model = DiscoveryModel(persistenceURL: url)
        let originalEntries = model.entries
        model.prompt = "Someone for a quiet hike"
        model.oracleTranscript = "um someone for a quiet hike"
        model.oracleContext = .plans
        model.reviewOracleQuery()
        let restored = DiscoveryModel(persistenceURL: url)
        XCTAssertEqual(restored.oracleStage, .review)
        XCTAssertEqual(restored.prompt, "Someone for a quiet hike")
        XCTAssertEqual(restored.oracleTranscript, "um someone for a quiet hike")
        XCTAssertEqual(restored.oracleContext, .plans)
        XCTAssertEqual(restored.entries, originalEntries)
    }

    func testSubmissionKeepsOneFrozenBatchAndDecisionsAcrossReload() throws {
        let url = temporaryURL()
        let model = DiscoveryModel(persistenceURL: url)
        model.prompt = "People who want to make things"
        XCTAssertTrue(model.submitOracleQuery())
        XCTAssertEqual(model.oracleStage, .thinking)
        let candidates = model.oracleResults
        XCTAssertFalse(candidates.isEmpty)
        let interrupted = DiscoveryModel(persistenceURL: url)
        XCTAssertEqual(interrupted.oracleStage, .review, "Interrupted thinking must return to an editable query.")
        model.finishOracleSearch()
        let passed = try XCTUnwrap(candidates.first)
        let requested = try XCTUnwrap(candidates.dropFirst().first)
        XCTAssertTrue(model.pass(passed))
        let requestID = try XCTUnwrap(model.reachOut(to: requested))
        XCTAssertEqual(model.entry(requestID)?.detail, "People who want to make things")
        XCTAssertFalse(model.entry(requestID)!.approvedByThem)
        XCTAssertEqual(model.oracleResults.count, candidates.count - 2, "Reviewing shouldn't refill the frozen batch.")
        let restored = DiscoveryModel(persistenceURL: url)
        XCTAssertEqual(restored.oracleStage, .results)
        XCTAssertEqual(restored.oracleResults, model.oracleResults)
        XCTAssertEqual(restored.entry(requestID), model.entry(requestID))
        XCTAssertTrue(restored.passedCandidateIDs.contains(passed.id))
        XCTAssertNil(restored.reachOut(to: requested))
    }

    func testFreshSearchHasIndependentOfferIDsAndPreservesHistory() throws {
        let url = temporaryURL()
        let model = DiscoveryModel(persistenceURL: url)
        model.prompt = "An outdoor friend"
        XCTAssertTrue(model.submitOracleQuery())
        model.finishOracleSearch()
        let before = model.oracleResults
        let id = try XCTUnwrap(model.reachOut(to: before[0]))
        let entry = try XCTUnwrap(model.entry(id))
        model.newOracleQuery()
        XCTAssertEqual(model.oracleStage, .compose)
        model.prompt = "Someone to cook with"
        model.reviewOracleQuery()
        XCTAssertTrue(model.submitOracleQuery())
        XCTAssertTrue(Set(before.map(\.id)).isDisjoint(with: model.oracleResults.map(\.id)))
        XCTAssertNotEqual(before.first?.seed, model.oracleResults.first?.seed)
        XCTAssertEqual(model.entry(id), entry)
    }

    func testFailedWritesDoNotClaimARequestOrConsumeACandidate() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data("This is a file, not a directory".utf8).write(to: directory)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let model = DiscoveryModel(persistenceURL: directory.appending(path: "cannot-write.json"))
        let candidate = try XCTUnwrap(model.availableCandidates.first)
        let entries = model.entries
        XCTAssertNil(model.reachOut(to: candidate))
        XCTAssertEqual(model.entries, entries)
        XCTAssertFalse(model.pass(candidate))
        XCTAssertFalse(model.passedCandidateIDs.contains(candidate.id))
        model.prompt = "Someone for a walk"
        XCTAssertFalse(model.submitOracleQuery())
        XCTAssertEqual(model.oracleStage, .review)
        XCTAssertNotNil(model.persistenceError)
    }

    func testDemoRefillIsAdditiveBoundedAndIdempotent() throws {
        let url = temporaryURL()
        let model = DiscoveryModel(persistenceURL: url, demoMode: true)
        model.decline("demo-5")
        model.revoke("demo-2")
        model.reveal("demo-0")
        model.recordViewing("demo-0")
        let passed = try XCTUnwrap(model.availableCandidates.first)
        XCTAssertTrue(model.pass(passed))
        let history = model.entries
        XCTAssertTrue(model.replenishDemoConnections())
        XCTAssertEqual(model.readyEntries.count, 3)
        XCTAssertEqual(model.pending(outgoing: false).count, 5)
        XCTAssertEqual(model.pending(outgoing: true).count, 3)
        XCTAssertEqual(model.foundEntries.count, 8)
        XCTAssertEqual(Set(model.foundEntries.map(\.id)).count, 8)
        for entry in history { XCTAssertEqual(model.entry(entry.id), entry) }
        XCTAssertTrue(model.passedCandidateIDs.contains(passed.id))
        let refilled = model.entries
        XCTAssertTrue(model.replenishDemoConnections())
        XCTAssertEqual(model.entries, refilled)
        XCTAssertEqual(DiscoveryModel(persistenceURL: url, demoMode: true).entries, refilled)
        let live = DiscoveryModel()
        let original = live.entries
        XCTAssertTrue(live.replenishDemoConnections())
        XCTAssertEqual(live.entries, original)
    }

    func testDemoReciprocityAppliesToFourOfFiveOffersAndDefaultsOff() throws {
        let demo = DiscoveryModel(demoMode: true)
        let live = DiscoveryModel()
        var mutual = 0
        for seed in [12, 14, 16, 18, 20] {
            let candidate = DiscoveryCandidate(seed: seed, batchID: "reciprocity")
            let demoID = try XCTUnwrap(demo.reachOut(to: candidate))
            let liveID = try XCTUnwrap(live.reachOut(to: candidate))
            if demo.entry(demoID)?.isReady == true { mutual += 1 }
            XCTAssertFalse(try XCTUnwrap(live.entry(liveID)).approvedByThem)
        }
        XCTAssertEqual(mutual, 4)
    }

    func testOpeningExhaustedOracleReturnsToComposerWithoutErasingDecisions() throws {
        let model = DiscoveryModel(persistenceURL: temporaryURL())
        model.prompt = "Someone for a walk"
        XCTAssertTrue(model.submitOracleQuery())
        model.finishOracleSearch()
        let candidates = model.oracleResults
        XCTAssertFalse(candidates.isEmpty)
        XCTAssertTrue(model.pass(candidates[0]))
        model.prepareOracleForOpening()
        XCTAssertEqual(model.oracleStage, .results, "Remaining results must remain available.")
        for candidate in candidates.dropFirst() { XCTAssertTrue(model.pass(candidate)) }
        let decisions = model.passedCandidateIDs
        let entries = model.entries
        model.prepareOracleForOpening()
        XCTAssertEqual(model.oracleStage, .compose)
        XCTAssertEqual(model.prompt, "Someone for a walk")
        XCTAssertEqual(model.passedCandidateIDs, decisions)
        XCTAssertEqual(model.entries, entries)
        XCTAssertTrue(model.submitOracleQuery())
        XCTAssertTrue(Set(candidates.map(\.id)).isDisjoint(with: model.oracleResults.map(\.id)))
    }

    func testDemoRefillHonorsFiltersAndRollsBackOnFailedPersistence() throws {
        let model = DiscoveryModel(demoMode: true)
        model.options.preferences.gender = .women
        model.options.preferences.ageRange = .twentyFiveToThirtyFour
        let existingIDs = Set(model.entries.map(\.id))
        XCTAssertTrue(model.replenishDemoConnections())
        let added = model.entries.filter { !existingIDs.contains($0.id) }
        XCTAssertFalse(added.isEmpty)
        for entry in added {
            let candidate = DiscoveryCandidate(seed: entry.seed)
            XCTAssertEqual(candidate.gender, .women)
            XCTAssertTrue((25...34).contains(candidate.age))
            XCTAssertEqual(candidate.location, .city)
            XCTAssertTrue(candidate.isFriendOfFriend)
        }
        let blocker = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data("file".utf8).write(to: blocker)
        addTeardownBlock { try? FileManager.default.removeItem(at: blocker) }
        let failing = DiscoveryModel(persistenceURL: blocker.appending(path: "discovery.json"), demoMode: true)
        let original = failing.entries
        XCTAssertFalse(failing.replenishDemoConnections())
        XCTAssertEqual(failing.entries, original)
        XCTAssertNotNil(failing.persistenceError)
    }

    private func temporaryURL() -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appending(path: "discovery.json")
    }
}
