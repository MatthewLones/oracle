import AVFoundation
import XCTest
@testable import MyApp

@MainActor final class DailyJournalTests: XCTestCase {
    private func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    func testDemoCitationsPointInsideRealPlayableDemoRecordings() async throws {
        XCTAssertEqual(JournalDemoSource.all.count, 3)
        for demo in JournalDemoSource.all {
            let url = try XCTUnwrap(MediaLibrary.shared.url(for: demo.filename))
            let duration = try await AVURLAsset(url: url).load(.duration).seconds
            XCTAssertEqual(duration, demo.duration, accuracy: 0.15)
            XCTAssertEqual(demo.bullets.count, 3)
            XCTAssertGreaterThan(demo.bullets[1].seconds, 0)
            for bullet in demo.bullets { XCTAssertTrue((0..<duration).contains(bullet.seconds)) }
        }
    }
    func testRealEntryReplacesDemoForItsDayAndPersistsItsOriginalCitation() throws {
        let root = folder()
        let journal = DailyJournalStore(directory: root, automaticProcessing: false)
        let now = Date()
        let bullet = SummaryBullet(id: "b", text: "Made time for a walk.", reference: SourceReference(postID: "real", seconds: 12.5))
        journal.persist(JournalRecording(id: "real", ownerID: "evan", date: now, filename: "real.m4a", bullets: [bullet], status: .ready))
        let restored = DailyJournalStore(directory: root, automaticProcessing: false)
        let days = restored.days(ownerID: "evan", validPostIDs: ["real"], today: now)
        XCTAssertEqual(days.count, 3)
        XCTAssertFalse(try XCTUnwrap(days.first).demo)
        XCTAssertEqual(days.first?.bullets.first?.reference.seconds, 12.5)
        XCTAssertTrue(restored.days(ownerID: "matt", validPostIDs: ["real"], today: now).allSatisfy(\.demo))
        XCTAssertTrue(restored.days(ownerID: "evan", validPostIDs: [], today: now).allSatisfy(\.demo), "Deleted sources must also disappear from the journal.")
    }
    func testCallJournalUsesOnlyCallerWordsAndPreservesUtteranceTimes() {
        let call = OracleCallMetadata(id: "call", duration: 30, voice: "ripple", accent: "Australian", speakingStyle: "Confident", transcript: [
            .init(id: "a", speaker: .assistant, text: "You could go to Paris.", startMilliseconds: 0, endMilliseconds: 3000),
            .init(id: "b", speaker: .user, text: "I felt", startMilliseconds: 5000, endMilliseconds: 5500),
            .init(id: "c", speaker: .user, text: " better after a walk.", startMilliseconds: 5500, endMilliseconds: 9000)
        ])
        let segments = DailyJournalStore.callerSegments(call)
        XCTAssertEqual(segments.count, 1)
        XCTAssertEqual(segments[0].text, "I felt better after a walk.")
        XCTAssertEqual(segments[0].start, 5)
        XCTAssertFalse(segments.contains { $0.text.contains("Paris") })
    }
    func testEveryRecordingCanEarnABoostWithoutAnsweringAQuestion() throws {
        let progress = ReflectionJournal(directory: folder())
        XCTAssertEqual(progress.complete(ownerID: "evan", answerID: "ordinary")?.points, 25)
        XCTAssertNil(progress.complete(ownerID: "evan", answerID: "ordinary"))
        XCTAssertEqual(progress.snapshot(for: "evan").awards.count, 1)
        XCTAssertTrue(progress.snapshot(for: "evan").answeredIDs.isEmpty)
    }
    func testAdditionalMessagesAreAdditiveAndDoNotRepeat() {
        let store = AppStore(persistenceURL: folder().appending(path: "state.json"), seed: AppStore.loadSeed())
        let existing = store.state.seed.messages
        store.seedMoreDemoMessages()
        XCTAssertEqual(store.state.seed.messages.count, existing.count + 12)
        XCTAssertEqual(Array(store.state.seed.messages.prefix(existing.count)), existing)
        store.seedMoreDemoMessages()
        XCTAssertEqual(store.state.seed.messages.count, existing.count + 12)
    }
}
