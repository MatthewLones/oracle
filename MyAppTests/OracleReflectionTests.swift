import XCTest
@testable import MyApp

@MainActor final class OracleReflectionTests: XCTestCase {
    private func folder() -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }
    func testTextAnswersAndPointsPersistOnceAndStayWithTheirAccount() throws {
        let root = folder()
        let progress = ReflectionJournal(directory: root)
        let answer = "The walk home with a friend gave me time to slow down and notice how good the day had been."
        let award = try XCTUnwrap(progress.complete(ownerID: "evan", questionID: "small-moment", answerID: "answer", text: answer))
        XCTAssertGreaterThan(award.points, 25)
        XCTAssertNil(progress.complete(ownerID: "evan", questionID: "small-moment", answerID: "answer", text: answer))
        XCTAssertTrue(progress.snapshot(for: "matt").awards.isEmpty)
        let restored = ReflectionJournal(directory: root)
        XCTAssertEqual(restored.snapshot(for: "evan").points, award.points)
        XCTAssertEqual(restored.snapshot(for: "evan").textAnswers.first?.text, answer)
        XCTAssertTrue(QuestionMasterLibrary.available(answeredIDs: restored.snapshot(for: "evan").answeredIDs).contains { $0.id == "small-moment-meaning" })
        XCTAssertFalse(QuestionMasterLibrary.available(answeredIDs: restored.snapshot(for: "evan").answeredIDs).contains { $0.id == "small-moment" })
    }
    func testEmptyTextAndUnknownQuestionsNeverEarnPoints() {
        let progress = ReflectionJournal(directory: folder())
        XCTAssertNil(progress.complete(ownerID: "evan", questionID: "small-moment", answerID: "empty", text: " \n "))
        XCTAssertNil(progress.complete(ownerID: "evan", questionID: "missing", answerID: "unknown", text: "An answer"))
        XCTAssertEqual(progress.snapshot(for: "evan").points, 0)
    }
    func testRejectedQuestionsPersistPerAccountWithoutEarningPointsOrUnlockingFollowups() throws {
        let root = folder()
        let progress = ReflectionJournal(directory: root)
        XCTAssertTrue(progress.reject(ownerID: "evan", questionID: "small-moment"))
        let restored = ReflectionJournal(directory: root)
        XCTAssertEqual(restored.snapshot(for: "evan").rejectedIDs, ["small-moment"])
        XCTAssertTrue(restored.snapshot(for: "matt").rejectedIDs.isEmpty)
        XCTAssertTrue(restored.snapshot(for: "evan").answeredIDs.isEmpty)
        XCTAssertEqual(restored.snapshot(for: "evan").points, 0)
        let store = AppStore(persistenceURL: root.appending(path: "state.json"), seed: AppStore.loadSeed())
        XCTAssertTrue(store.reflections.reject(ownerID: store.me.id, questionID: "small-moment"))
        XCTAssertFalse(store.availableReflectionQuestions.contains { ["small-moment", "small-moment-meaning"].contains($0.id) })
    }
    func testOlderReflectionProgressLoadsWithoutARejectionField() throws {
        let original = Data("{\"ownerID\":\"evan\",\"awards\":[],\"textAnswers\":[]}".utf8)
        let decoded = try AppStore.decoder().decode(ReflectionSnapshot.self, from: original)
        XCTAssertEqual(decoded.ownerID, "evan")
        XCTAssertTrue(decoded.rejectedIDs.isEmpty)
    }
    func testQuestionHistorySurvivesDeletionAndKeepsAnswers() throws {
        let root = folder()
        let progress = ReflectionJournal(directory: root)
        progress.remember(ownerID: "evan", questionID: "small-moment")
        let award = try XCTUnwrap(progress.complete(ownerID: "evan", questionID: "small-moment", answerID: "kept", text: "I had a long walk with a friend."))
        XCTAssertTrue(progress.reject(ownerID: "evan", questionID: "small-moment"))
        let restored = ReflectionJournal(directory: root).snapshot(for: "evan")
        XCTAssertTrue(restored.offeredIDs.contains("small-moment"))
        XCTAssertEqual(restored.textAnswers.first?.text, "I had a long walk with a friend.")
        XCTAssertEqual(restored.points, award.points)
    }
    func testUnwrappedDiscoveriesLeaveFoundYouAndTorontoPlansAreVaried() throws {
        let model = DiscoveryModel()
        let ready = try XCTUnwrap(model.readyEntries.first)
        model.reveal(ready.id)
        XCTAssertFalse(model.foundEntries.contains { $0.id == ready.id })
        XCTAssertFalse(model.readyEntries.contains { $0.id == ready.id })
        XCTAssertTrue(try XCTUnwrap(model.entry(ready.id)).revealed)
        for person in AppStore.loadSeed().people {
            let plans = TorontoAdventure.plans(for: person.id)
            XCTAssertEqual(Set(plans.map(\.id)).count, 3)
            XCTAssertTrue(plans.allSatisfy { $0.mapURL.absoluteString.contains("Toronto") && $0.url.scheme == "https" })
        }
        XCTAssertEqual(Set(TorontoAdventure.all.map(\.venue)).count, 10)
    }
    func testSevenTierBoundariesAndProgressAreBounded() {
        XCTAssertEqual(ReflectionTier.all.count, 7)
        XCTAssertEqual(ReflectionTier.current(points: 99).name, "Seed")
        XCTAssertEqual(ReflectionTier.current(points: 100).name, "Sprout")
        XCTAssertEqual(ReflectionTier.current(points: 250).name, "Rooted")
        for points in [-10, 0, 50, 100, 249, 250, 2399, 2400, 99999] {
            let tier = ReflectionTier.current(points: points)
            XCTAssertTrue((0...1).contains(tier.progress(points: points)))
        }
    }
    func testMutualDiscoveryAddsFriendWithoutChangingExistingJournal() throws {
        var seed = AppStore.loadSeed(); seed.friendIDs = []
        let url = folder().appending(path: "journal.json")
        let store = AppStore(persistenceURL: url, seed: seed)
        let before = store.state.seed.photos
        let person = try XCTUnwrap(store.people.first { $0.id != store.me.id })
        store.acceptDiscoveredFriend(person.id)
        store.acceptDiscoveredFriend(person.id)
        XCTAssertEqual(store.friends.map(\.id), [person.id])
        XCTAssertEqual(store.state.seed.photos, before)
        let restored = AppStore(persistenceURL: url, seed: seed)
        XCTAssertEqual(restored.friends.map(\.id), [person.id])
    }
    func testDiscoveryNoticeAppearsOncePerStageAndSurvivesRelaunch() throws {
        let url = folder().appending(path: "discovery.json")
        let model = DiscoveryModel(persistenceURL: url)
        var seen: Set<String> = []
        while let entry = model.claimNewDiscoveryNotice() { XCTAssertTrue(seen.insert(entry.id).inserted) }
        XCTAssertGreaterThan(seen.count, 0)
        XCTAssertNil(DiscoveryModel(persistenceURL: url).claimNewDiscoveryNotice())
        let pending = try XCTUnwrap(model.pending(outgoing: false).first)
        model.approve(pending.id)
        XCTAssertEqual(model.claimNewDiscoveryNotice()?.id, pending.id)
        XCTAssertNil(model.claimNewDiscoveryNotice())
    }
    func testMattOwnerUpgradePreservesEveryAccountMediaAndPreferencesAndOnlySwitchesOnce() throws {
        let url = folder().appending(path: "state.json")
        var seed = AppStore.loadSeed(); seed.currentUserID = "evan"
        let old = AppStore(persistenceURL: url, seed: seed)
        let matt = try XCTUnwrap(old.state.seed.people.firstIndex { $0.id == "matt" })
        old.state.seed.people[matt].instagram = "custom-handle"
        old.state.hapticsEnabled = false
        let before = old.state
        let upgraded = AppStore(persistenceURL: url)
        XCTAssertEqual(upgraded.me.id, "matt")
        XCTAssertEqual(upgraded.me.name, "Matt Lones")
        XCTAssertEqual(upgraded.me.username, "mattlones")
        XCTAssertEqual(upgraded.me.avatar, before.seed.people[matt].avatar)
        XCTAssertEqual(upgraded.me.instagram, "custom-handle")
        XCTAssertEqual(upgraded.state.seed.photos, before.seed.photos)
        XCTAssertEqual(upgraded.state.seed.messages, before.seed.messages)
        XCTAssertEqual(upgraded.person("evan"), before.seed.people.first { $0.id == "evan" })
        XCTAssertFalse(upgraded.state.hapticsEnabled)
        XCTAssertTrue(upgraded.switchAccount(to: "evan"))
        XCTAssertEqual(AppStore(persistenceURL: url).me.id, "evan")
    }
    func testRichActivitySendsWithoutTextAndSurvivesReloadAndOlderMessagesStillDecode() throws {
        let url = folder().appending(path: "state.json")
        let seed = AppStore.loadSeed()
        let store = AppStore(persistenceURL: url, seed: seed)
        let recipient = try XCTUnwrap(store.people.first { $0.id != store.me.id })
        let plan = TorontoAdventure.all[0]
        let id = try XCTUnwrap(store.sendMessage("", to: recipient.id, activity: plan))
        let restored = AppStore(persistenceURL: url, seed: seed)
        let message = try XCTUnwrap(restored.messages(with: recipient.id).first { $0.id == id })
        XCTAssertEqual(message.activity, plan)
        XCTAssertTrue(message.text.isEmpty)
        let oldJSON = Data("{\"id\":\"old\",\"senderID\":\"evan\",\"recipientID\":\"matt\",\"text\":\"hi\",\"date\":\"2026-12-06T00:00:00Z\"}".utf8)
        let old = try AppStore.decoder().decode(ChatMessage.self, from: oldJSON)
        XCTAssertEqual(old.text, "hi"); XCTAssertNil(old.activity)
    }
    func testDiscoveryNoticesArriveAsDurableBatchWithoutReorderingApprovedCards() throws {
        let url = folder().appending(path: "discovery.json")
        let model = DiscoveryModel(persistenceURL: url)
        let batch = model.claimNewDiscoveryNotices()
        XCTAssertGreaterThan(batch.count, 1)
        XCTAssertTrue(model.claimNewDiscoveryNotices().isEmpty)
        XCTAssertTrue(DiscoveryModel(persistenceURL: url).claimNewDiscoveryNotices().isEmpty)
        let incoming = try XCTUnwrap(model.pending(outgoing: false).first)
        let originalOrder = model.foundEntries.map(\.id)
        model.approve(incoming.id)
        XCTAssertEqual(model.foundEntries.map(\.id), originalOrder)
        XCTAssertEqual(model.claimNewDiscoveryNotices().map(\.id), [incoming.id])
        model.reveal(incoming.id)
        XCTAssertFalse(model.foundEntries.contains { $0.id == incoming.id })
    }

}
