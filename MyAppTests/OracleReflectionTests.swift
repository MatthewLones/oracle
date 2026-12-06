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
    func testFreshLaunchRestoresElevenQuestionsWithoutChangingSavedAnswersOrRejections() throws {
        let root = folder(), url = root.appending(path: "state.json")
        let store = AppStore(persistenceURL: url, seed: AppStore.loadSeed())
        XCTAssertEqual(store.availableReflectionQuestions.count, 11)
        let first = try XCTUnwrap(store.availableReflectionQuestions.first)
        XCTAssertNotNil(store.reflections.complete(ownerID: store.me.id, questionID: first.id, answerID: "kept-answer", text: "A walk with a friend helped me feel understood."))
        XCTAssertEqual(store.availableReflectionQuestions.count, 10)
        for _ in 0..<10 {
            let question = try XCTUnwrap(store.availableReflectionQuestions.first)
            XCTAssertTrue(store.reflections.reject(ownerID: store.me.id, questionID: question.id))
        }
        XCTAssertTrue(store.availableReflectionQuestions.isEmpty)
        let file = root.appending(path: "OracleReflections/\(store.me.id).json")
        let saved = try Data(contentsOf: file)
        let restored = AppStore(persistenceURL: url, seed: AppStore.loadSeed())
        XCTAssertEqual(restored.availableReflectionQuestions.count, 11)
        XCTAssertEqual(Set(restored.availableReflectionQuestions.map(\.id)).count, 11)
        XCTAssertEqual(restored.reflections.snapshot(for: restored.me.id).textAnswers.first?.id, "kept-answer")
        XCTAssertEqual(restored.reflections.snapshot(for: restored.me.id).rejectedIDs.count, 10)
        XCTAssertEqual(try Data(contentsOf: file), saved, "Refilling the session must not rewrite durable history.")
        let next = try XCTUnwrap(restored.availableReflectionQuestions.first)
        XCTAssertTrue(restored.reflections.reject(ownerID: restored.me.id, questionID: next.id))
        XCTAssertEqual(restored.availableReflectionQuestions.count, 10)
        XCTAssertTrue(restored.switchAccount(to: "evan"))
        XCTAssertEqual(restored.availableReflectionQuestions.count, 11)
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

    func testDurationBasedDemoMultipliersCoverTheRequestedRange() {
        for (duration, expected) in [(0.0, 1.2), (14.9, 1.2), (15, 1.4), (30, 1.6), (60, 1.8), (120, 2.0), (900, 2.0)] {
            XCTAssertEqual(ReflectionJournal.demoMultiplier(duration: duration), expected)
        }
        XCTAssertEqual(ReflectionJournal.demoMultiplier(duration: .nan), 1.2)
    }
    func testMultipliersAreBoundedPersistedAndNeverRewriteHistoricalAwards() throws {
        let journal = ReflectionJournal(directory: folder())
        let demo = try XCTUnwrap(journal.complete(ownerID: "matt", questionID: "small-moment", answerID: "demo", text: "A thoughtful moment."))
        XCTAssertEqual(demo.basePoints, 40); XCTAssertEqual(demo.multiplier, 1.2); XCTAssertEqual(demo.points, 48)
        XCTAssertTrue(demo.displayedMultiplierReason.contains("recording length"))
        let low = try XCTUnwrap(journal.complete(ownerID: "matt", questionID: "feel-yourself", answerID: "low", duration: 2, qualityMultiplier: 0.2))
        XCTAssertEqual(low.points, 48); XCTAssertEqual(low.multiplier, 1.2)
        let high = try XCTUnwrap(journal.complete(ownerID: "matt", questionID: "quiet-gratitude", answerID: "high", duration: 3, qualityMultiplier: 9, qualityReason: "You connected a specific memory to a personal value."))
        XCTAssertEqual(high.points, 80); XCTAssertEqual(high.multiplier, 2)
        XCTAssertEqual(high.displayedMultiplierReason, "You connected a specific memory to a personal value.")
        XCTAssertEqual(try JSONDecoder().decode(ReflectionAward.self, from: JSONEncoder().encode(high)).multiplierReason, high.multiplierReason)
        let old = Data("{\"id\":\"old\",\"ownerID\":\"matt\",\"points\":65,\"previousTotal\":0,\"date\":\"2026-12-06T00:00:00Z\"}".utf8)
        let decoded = try AppStore.decoder().decode(ReflectionAward.self, from: old)
        XCTAssertEqual(decoded.points, 65); XCTAssertEqual(decoded.displayedMultiplier, 1)
        XCTAssertNil(decoded.basePoints)
    }
    func testCallContextUsesOnlyTheActiveOwnersSavedReflections() throws {
        let store = AppStore(persistenceURL: folder().appending(path: "state.json"), seed: AppStore.loadSeed())
        _ = store.reflections.complete(ownerID: "matt", questionID: "small-moment", answerID: "mine", text: "My lake walk mattered.")
        _ = store.reflections.complete(ownerID: "evan", questionID: "small-moment", answerID: "theirs", text: "Other account private answer.")
        let data = try JSONEncoder().encode(OracleCallContext.make(store: store))
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("Matt Lones")); XCTAssertTrue(text.contains("lake walk"))
        XCTAssertFalse(text.contains("Other account private"))
        XCTAssertTrue(text.contains("demoPortrait"))
    }

    func testDailyStreakDeduplicatesDaysAllowsTodayAndBreaksAfterAMissedDay() throws {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Toronto"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 17)))
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: now)! }
        XCTAssertEqual(ReflectionStreak.current(dates: [day(0), day(0), day(-1), day(-2)], now: now, calendar: calendar), .init(count: 3, completedToday: true))
        XCTAssertEqual(ReflectionStreak.current(dates: [day(-1), day(-2)], now: now, calendar: calendar), .init(count: 2, completedToday: false))
        XCTAssertEqual(ReflectionStreak.current(dates: [day(-2), day(-3)], now: now, calendar: calendar).count, 0)
        XCTAssertEqual(ReflectionStreak.current(dates: [day(1)], now: now, calendar: calendar).count, 0)
        let spring = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 17)))
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: spring))
        XCTAssertEqual(ReflectionStreak.current(dates: [spring, yesterday], now: spring, calendar: calendar).count, 2)
    }
    func testStreakAdvancesOnceADayAndStaysWithItsAccountAndSavedAwards() throws {
        let root = folder(); let journal = ReflectionJournal(directory: root)
        let first = try XCTUnwrap(journal.complete(ownerID: "matt", questionID: "small-moment", answerID: "one", text: "A walk mattered."))
        XCTAssertEqual(first.streakCount, 1); XCTAssertEqual(first.streakAdvanced, true)
        let second = try XCTUnwrap(journal.complete(ownerID: "matt", answerID: "two", duration: 2))
        XCTAssertEqual(second.streakCount, 1); XCTAssertEqual(second.streakAdvanced, false)
        let restored = ReflectionJournal(directory: root)
        XCTAssertEqual(restored.streak(for: "matt").count, 1)
        XCTAssertEqual(restored.streak(for: "evan").count, 0)
        _ = journal.complete(ownerID: "silent-call", answerID: "silent", duration: 2, countsForStreak: false)
        XCTAssertEqual(journal.streak(for: "silent-call").count, 0)
    }

}
