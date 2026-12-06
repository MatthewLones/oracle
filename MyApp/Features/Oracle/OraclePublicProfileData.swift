import Foundation

/// Presentation-only demo data. These defaults never replace saved contacts,
/// mint reflection awards, or alter private journals and recording history.
enum OraclePublicProfileData {
    struct Contacts {
        let instagram: String
        let snapchat: String
        let phone: String
    }
    static func contacts(for person: Person) -> Contacts {
        let index = TorontoAdventure.profileIDs.firstIndex(of: person.id) ?? person.id.utf8.reduce(0) { $0 + Int($1) } % 100
        func filled(_ value: String?, fallback: String, legacy: String? = nil) -> String {
            let clean = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return clean.isEmpty || clean == legacy ? fallback : clean
        }
        let handle = String(person.username.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }.prefix(15))
        let snapHandle = String(handle.filter { $0.isLetter || $0.isNumber }.prefix(15))
        return Contacts(instagram: filled(person.instagram, fallback: "@\(handle)", legacy: "@\(handle).demo"),
                        snapchat: filled(person.snapchat, fallback: snapHandle, legacy: "\(String(person.id.prefix(7))).oracle"),
                        phone: filled(person.phoneNumber, fallback: String(format: "+1 (416) 555-01%02d", index)))
    }
    static func streak(personID: String, earnedDates: [Date], now: Date = Date()) -> ReflectionStreak {
        let lengths = ["matt": 24, "evan": 27, "sophie": 22, "talia": 28, "tristan": 21,
                       "jiv": 25, "liam": 23, "justin": 26, "brett": 14, "juan": 9]
        let calendar = JournalCalendar.calendar
        let anchor = calendar.date(from: DateComponents(year: 2026, month: 12, day: 6))!
        let demoDays = (0..<(lengths[personID] ?? 0)).compactMap { calendar.date(byAdding: .day, value: -$0, to: anchor) }
        return ReflectionStreak.current(dates: earnedDates + demoDays, now: now)
    }
    static func connection(personID: String) -> String {
        let shared = [
            "evan": "Good conversations that go off on a tangent, and plans that leave room for something unexpected.",
            "matt": "A shared appetite for new ideas, honest conversation and actually making a plan happen.",
            "sophie": "You both notice the little things. A gallery wander usually turns into a much longer conversation.",
            "talia": "A similar sense of humour and an easy rhythm together. You tend to leave a catch-up with another plan.",
            "tristan": "You both enjoy learning by trying something. Friendly competition is usually part of the evening.",
            "jiv": "New food, live music and conversations that keep opening another door.",
            "liam": "You both like getting outside and talking things through without rushing to a conclusion.",
            "justin": "An easy mix of curiosity and humour. Films give you plenty to disagree about afterwards.",
            "brett": "You both appreciate people who follow through. A simple plan and a proper catch-up go a long way.",
            "juan": "You both make room for new people, new places and a little spontaneity."
        ]
        return shared[personID] ?? "A new connection, with more to discover together."
    }
}

extension ReflectionJournal {
    func profileStreak(for personID: String, now: Date = Date()) -> ReflectionStreak {
        OraclePublicProfileData.streak(personID: personID,
            earnedDates: snapshot(for: personID).awards.filter { $0.streakEligible != false }.map(\.date), now: now)
    }
}
