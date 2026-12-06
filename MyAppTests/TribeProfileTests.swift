import XCTest
@testable import MyApp

@MainActor final class TribeProfileTests: XCTestCase {
    private func source(_ id: String, _ iso: String, reflection: Bool = false) -> JournalPhoto {
        JournalPhoto(id: id, ownerID: "person", filename: "\(id).mp4",
                     date: ISO8601DateFormatter().date(from: iso)!, location: "", kind: .video, isReflection: reflection)
    }

    func testChaptersKeepAllProvidedSourcesInChronologicalMonths() {
        let january = source("jan", "2026-01-15T12:00:00Z")
        let laterJanuary = source("jan-later", "2026-01-20T12:00:00Z")
        let december = source("dec", "2026-12-03T12:00:00Z")
        let chapters = ProfileBookContents.chapters(sources: [december, laterJanuary, january])
        XCTAssertEqual(chapters.count, 2)
        XCTAssertEqual(chapters[0].sources.map(\.id), ["jan", "jan-later"])
        XCTAssertEqual(chapters[1].sources.map(\.id), ["dec"])
        XCTAssertEqual(ProfileBookContents.chapters(sources: [january]).first?.id, chapters.first?.id)
    }

    func testEmptyBookDoesNotInventLifeHistory() {
        let person = Person(id: "person", name: "Taylor", username: "taylor", avatar: "", homebase: "")
        let summary = ProfileBookContents.summary(person: person, sources: [], contexts: [:])
        XCTAssertTrue(summary.contains("Taylor"))
        XCTAssertFalse(summary.contains("born"))
        XCTAssertTrue(ProfileBookContents.chapters(sources: []).isEmpty)
    }

    func testQuestionContextTitlesAndCountsAreDerivedFromTheSource() {
        let person = Person(id: "person", name: "Taylor", username: "taylor", avatar: "", homebase: "")
        let answer = source("answer", "2026-12-03T12:00:00Z")
        let context = PostContext(purpose: .note, audience: .privateOnly, eventID: nil,
                                  questionID: "question", questionText: "What made you smile?",
                                  includeInBook: true, bookRecipientIDs: [], discoveryEligible: false)
        XCTAssertEqual(ProfileBookContents.sourceTitle(answer, context: context), "What made you smile?")
        let summary = ProfileBookContents.summary(person: person, sources: [answer], contexts: [answer.id: context])
        XCTAssertTrue(summary.contains("1 question answered"))
        XCTAssertFalse(summary.contains("daily reflection"))
    }

    func testCitationTimestampHandlesMalformedValuesSafely() {
        XCTAssertEqual(ProfileBookContents.timestamp(77.9), "1:17")
        XCTAssertEqual(ProfileBookContents.timestamp(-15), "0:00")
        XCTAssertEqual(ProfileBookContents.timestamp(.nan), "0:00")
        XCTAssertEqual(ProfileBookContents.timestamp(.infinity), "0:00")
    }
}
