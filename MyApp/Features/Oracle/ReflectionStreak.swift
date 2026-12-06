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

struct ReflectionStreakBadge: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let dates = store.reflections.snapshot(for: store.me.id).awards.filter { $0.streakEligible != false }.map(\.date)
        return TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let streak = ReflectionStreak.current(dates: dates, now: max(timeline.date, Date()))
            let firstDay = streak.count == 1 && streak.completedToday
            HStack(spacing: firstDay ? 5 : 3) {
                Image(systemName: streak.completedToday ? "flame.fill" : "flame").font(.system(size: firstDay ? 15 : 10, weight: .medium))
                Text("\(streak.count)").font(.system(size: firstDay ? 14 : 10, weight: .semibold)).monospacedDigit()
            }.foregroundStyle(streak.count > 0 ? DiscoveryStyle.forest : .secondary)
                .padding(.horizontal, firstDay ? 12 : 8).padding(.vertical, firstDay ? 7 : 5)
                .background(.white.opacity(0.9), in: Capsule())
                .overlay(Capsule().stroke(JournalStyle.line, lineWidth: 0.6))
                .accessibilityElement(children: .ignore).accessibilityLabel("Daily reflection streak")
                .accessibilityValue("\(streak.count) days\(streak.completedToday ? ", reflected today" : "")")
                .accessibilityIdentifier("reflection.streak.badge")
        }.frame(height: 36).frame(maxWidth: .infinity).allowsHitTesting(false)
    }
}
