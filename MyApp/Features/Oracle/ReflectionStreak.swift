import SwiftUI

struct ReflectionStreak: Equatable {
    let count: Int
    let completedToday: Bool
    static func current(dates: [Date], now: Date, calendar: Calendar = JournalCalendar.calendar) -> Self {
        let today = calendar.startOfDay(for: now)
        let days = Set(dates.filter { $0 <= now }.map { calendar.startOfDay(for: $0) })
        let completed = days.contains(today)
        var cursor = completed ? today : calendar.date(byAdding: .day, value: -1, to: today) ?? today
        var count = 0
        while days.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return Self(count: count, completedToday: completed)
    }
}

extension ReflectionJournal {
    func streak(for ownerID: String, now: Date = Date()) -> ReflectionStreak {
        ReflectionStreak.current(dates: snapshot(for: ownerID).awards.filter { $0.streakEligible != false }.map(\.date), now: now)
    }
}

/// Public identity detail: mounted only on an opened profile card.
struct ProfileStreakBadge: View {
    let personID: String
    @Environment(AppStore.self) private var store
    var body: some View {
        let dates = store.reflections.snapshot(for: personID).awards.filter { $0.streakEligible != false }.map(\.date)
        return TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let streak = OraclePublicProfileData.streak(personID: personID, earnedDates: dates, now: max(timeline.date, Date()))
            HStack(spacing: 4) {
                Image(systemName: streak.count > 0 ? "flame.fill" : "flame")
                    .font(.system(size: 15, weight: .medium))
                Text("\(streak.count)").font(.system(size: 14, weight: .semibold)).monospacedDigit()
            }.foregroundStyle(Color(red: 0.9, green: 0.35, blue: 0.12))
                .accessibilityElement(children: .ignore).accessibilityLabel("Reflection streak")
                .accessibilityValue("\(streak.count) \(streak.count == 1 ? "day" : "days")")
                .accessibilityIdentifier("profile.streak.\(personID)")
        }.allowsHitTesting(false)
    }
}
