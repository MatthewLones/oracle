import XCTest
@testable import MyApp

@MainActor
final class QuestionMasterTests: XCTestCase {
    private func photo(_ id: String, owner: String = "owner", date: Date = Date(timeIntervalSince1970: 100)) -> JournalPhoto {
        JournalPhoto(id: id, ownerID: owner, filename: "\(id).mp4", date: date, location: "", kind: .video)
    }

    private func context(_ questionID: String?, text: String = "Original question") -> PostContext {
        PostContext(purpose: .note, audience: .privateOnly, eventID: nil, questionID: questionID,
                    questionText: text, includeInBook: true, bookRecipientIDs: [], discoveryEligible: false)
    }

    func testFollowupsBecomeAvailableOnlyAfterTheirSourceQuestionIsAnswered() throws {
        let followup = try XCTUnwrap(QuestionMasterLibrary.questions.first { $0.followsQuestionID != nil })
        let parent = try XCTUnwrap(followup.followsQuestionID)
        let initial = QuestionMasterLibrary.available(answeredIDs: [])
        XCTAssertTrue(initial.contains { $0.id == parent })
        XCTAssertFalse(initial.contains { $0.id == followup.id })
        let afterAnswer = QuestionMasterLibrary.available(answeredIDs: [parent])
        XCTAssertFalse(afterAnswer.contains { $0.id == parent })
        XCTAssertTrue(afterAnswer.contains { $0.id == followup.id })
        XCTAssertFalse(QuestionMasterLibrary.available(answeredIDs: [parent, followup.id]).contains { $0.id == followup.id })
    }

    func testCategoryFilteringPreservesEligibilityAndDoesNotRepeatAnswers() throws {
        let base = try XCTUnwrap(QuestionMasterLibrary.questions.first { $0.category == .people && $0.followsQuestionID == nil })
        let filtered = QuestionMasterLibrary.available(answeredIDs: [base.id], category: .people)
        XCTAssertFalse(filtered.isEmpty)
        XCTAssertTrue(filtered.allSatisfy { $0.category == .people })
        XCTAssertFalse(filtered.contains { $0.id == base.id })
        XCTAssertTrue(QuestionMasterLibrary.available(answeredIDs: Set(QuestionMasterLibrary.questions.map(\.id))).isEmpty)
    }

    func testQuestionGraphUsesStableUniqueIDsAndResolvableParentsWithoutCycles() {
        let questions = QuestionMasterLibrary.questions
        let ids = Set(questions.map(\.id))
        XCTAssertEqual(ids.count, questions.count, "Duplicate IDs would attach an answer to the wrong card")
        for question in questions {
            var visited: Set<String> = [question.id]
            var parent = question.followsQuestionID
            while let id = parent {
                XCTAssertTrue(ids.contains(id), "A follow-up cannot become eligible if its parent is missing")
                guard visited.insert(id).inserted else { XCTFail("Question follow-up cycle"); break }
                parent = QuestionMasterLibrary.question(id)?.followsQuestionID
            }
        }
    }

    func testAnswerResolverIgnoresOtherOwnersDeletedSourcesAndMissingAssociations() {
        let own = photo("own"), other = photo("other", owner: "friend"), unassociated = photo("unassociated")
        let metadata = ["own": context("small-moment"), "other": context("home-feeling"),
                        "deleted": context("proud-effort"), "unassociated": context(nil)]
        XCTAssertEqual(QuestionMasterLibrary.answerPhotos(ownerID: "owner", photos: [other, unassociated, own], contexts: metadata).map(\.id), ["own"])
        XCTAssertEqual(QuestionMasterLibrary.answeredIDs(ownerID: "owner", photos: [other, unassociated, own], contexts: metadata), ["small-moment"])
        XCTAssertTrue(QuestionMasterLibrary.answerPhotos(ownerID: "owner", photos: [own], contexts: metadata, questionID: "another").isEmpty)
    }

    func testAnswerOrderingKeepsEveryAnswerAndUsesStableTies() {
        let early = photo("early", date: Date(timeIntervalSince1970: 50))
        let sameA = photo("a"), sameB = photo("b")
        let metadata = ["early": context("q"), "a": context("q"), "b": context("q")]
        XCTAssertEqual(QuestionMasterLibrary.answerPhotos(ownerID: "owner", photos: [sameB, early, sameA], contexts: metadata, questionID: "q").map(\.id), ["early", "a", "b"])
        XCTAssertEqual(QuestionMasterLibrary.answeredIDs(ownerID: "owner", photos: [sameB, early, sameA], contexts: metadata), ["q"])
    }

    func testDraftsRemainResumableWithoutCountingAsAnswers() throws {
        let item = PublicationMedia(filename: "capture.mp4", kind: .video, date: Date(timeIntervalSince1970: 100))
        let questionDraft = PublicationDraft(items: [item], purpose: .note, questionID: "small-moment", questionText: "Original wording")
        let generic = PublicationDraft(items: [item])
        let empty = PublicationDraft(items: [], purpose: .note, questionID: "home-feeling")
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let restored = try AppStore.decoder().decode(PublicationDraft.self, from: encoder.encode(questionDraft))
        XCTAssertEqual(restored.questionText, "Original wording")
        XCTAssertEqual(restored.questionID, "small-moment")
        XCTAssertEqual(QuestionMasterLibrary.draftQuestions([generic, empty, restored]).map(\.id), [questionDraft.id])
        XCTAssertTrue(QuestionMasterLibrary.answeredIDs(ownerID: "owner", photos: [], contexts: [:]).isEmpty)
    }

    func testPrivateQuestionAnswerKeepsAssociationAndPrivacyAcrossRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "question-tests-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "journal.json")
        let owner = Person(id: "owner", name: "Owner", username: "owner", avatar: "", homebase: "")
        let friend = Person(id: "friend", name: "Friend", username: "friend", avatar: "", homebase: "")
        let seed = SeedData(currentUserID: owner.id, people: [owner, friend], photos: [], messages: [], friendIDs: [friend.id])
        let store = AppStore(persistenceURL: url, seed: seed)
        let source = try XCTUnwrap(AppStore.loadSeed().photos.first(where: { $0.kind == .video }))
        let draft = PublicationDraft(items: [PublicationMedia(filename: source.filename, kind: source.kind, date: Date())],
                                     purpose: .note, questionID: "small-moment", questionText: "What small moment would you like to remember?")
        XCTAssertTrue(store.saveDraft(draft))
        XCTAssertTrue(QuestionMasterLibrary.answeredIDs(ownerID: owner.id, photos: store.state.seed.photos, contexts: store.state.tribe.posts).isEmpty)
        XCTAssertTrue(store.publish(draft: draft, options: PublicationOptions(purpose: .note)))
        XCTAssertTrue(store.publish(draft: draft, options: PublicationOptions(purpose: .note)), "Repeated completion is idempotent")
        let restored = AppStore(persistenceURL: url, seed: seed)
        let answers = QuestionMasterLibrary.answerPhotos(ownerID: owner.id, photos: restored.state.seed.photos, contexts: restored.state.tribe.posts)
        XCTAssertEqual(answers.count, 1)
        let answer = try XCTUnwrap(answers.first)
        let saved = try XCTUnwrap(restored.postContext(for: answer.id))
        XCTAssertEqual(saved.questionID, draft.questionID)
        XCTAssertEqual(saved.questionText, draft.questionText)
        XCTAssertFalse(saved.discoveryEligible)
        XCTAssertTrue(saved.audience.isPrivate)
        XCTAssertTrue(restored.bookPhotos(for: owner.id).contains(answer))
        XCTAssertFalse(restored.bookPhotos(for: owner.id, viewerID: friend.id).contains(answer))
        XCTAssertFalse(restored.canView(answer, viewerID: friend.id))
        XCTAssertFalse(restored.homeFeed(selectedDates: [:]).contains { $0.photo?.id == answer.id }, "A saved-only answer stays off Home")
        XCTAssertFalse(restored.hasDailyReflection(on: answer.date), "A normal question answer is a note, not a daily reflection")
    }
}
