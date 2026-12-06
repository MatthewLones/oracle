import XCTest
@testable import MyApp

@MainActor final class OraclePublicProfileTests: XCTestCase {
    func testDemoContactsFillGapsWithoutReplacingSavedContacts() {
        var person = Person(id: "liam", name: "Liam", username: "liam", avatar: "", homebase: "")
        let demo = OraclePublicProfileData.contacts(for: person)
        XCTAssertTrue(demo.instagram.hasPrefix("@")); XCTAssertTrue(demo.phone.contains("555-01"))
        XCTAssertFalse(demo.snapchat.isEmpty); XCTAssertNil(person.instagram)
        person.instagram = "@my.real.handle"; person.snapchat = "my.real.snap"; person.phoneNumber = "+1 613 555 0199"
        let saved = OraclePublicProfileData.contacts(for: person)
        XCTAssertEqual(saved.instagram, person.instagram); XCTAssertEqual(saved.snapchat, person.snapchat); XCTAssertEqual(saved.phone, person.phoneNumber)
    }
    func testGeneratedContactSuffixesAreReplacedWithPlainHandles() {
        var person = Person(id: "liam", name: "Liam", username: "liam", avatar: "", homebase: "")
        person.instagram = "@liam.demo"; person.snapchat = "liam.oracle"
        let contacts = OraclePublicProfileData.contacts(for: person)
        XCTAssertEqual(contacts.instagram, "@liam"); XCTAssertEqual(contacts.snapchat, "liam")
        XCTAssertEqual(person.instagram, "@liam.demo", "Presentation cleanup must not overwrite saved profile data.")
    }
    func testDisplayStreaksUseSeparateDemoDaysAndStillBreakAfterAMissedDay() throws {
        let cal = JournalCalendar.calendar
        let today = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 12)))
        let tomorrow = try XCTUnwrap(cal.date(byAdding: .day, value: 1, to: today))
        let later = try XCTUnwrap(cal.date(byAdding: .day, value: 2, to: today))
        XCTAssertEqual(OraclePublicProfileData.streak(personID: "matt", earnedDates: [], now: today).count, 24)
        XCTAssertEqual(OraclePublicProfileData.streak(personID: "matt", earnedDates: [tomorrow], now: tomorrow).count, 25)
        XCTAssertEqual(OraclePublicProfileData.streak(personID: "matt", earnedDates: [], now: later).count, 0)
        XCTAssertEqual(ReflectionStreak.current(dates: [], now: today).count, 0)
    }
    func testSharedActivityCompletionPersistsAndOnlyAppearsForThePair() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "shared.json"), journal = SharedActivityJournal(url: url)
        let plan = try XCTUnwrap(journal.next(owner: "matt", person: "liam").first)
        let original = journal.past(owner: "matt", person: "liam").count
        XCTAssertTrue(journal.markDone(plan, owner: "matt", person: "liam"))
        XCTAssertTrue(journal.markDone(plan, owner: "matt", person: "liam"))
        let restored = SharedActivityJournal(url: url)
        XCTAssertEqual(restored.past(owner: "liam", person: "matt").count, original + 1)
        XCTAssertFalse(restored.next(owner: "matt", person: "liam").contains { $0.id == plan.id })
        XCTAssertFalse(restored.past(owner: "matt", person: "justin").contains { !$0.isDemo })
    }
}
