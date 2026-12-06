import EventKit
import Foundation
import Observation

@MainActor @Observable final class NativeIntegrationAccess {
    private let events = EKEventStore()
    private(set) var calendars: [EKCalendar] = []
    func request(_ provider: IntegrationProvider) async throws {
        let allowed: Bool
        if provider == .reminders { allowed = try await events.requestFullAccessToReminders() }
        else { allowed = try await events.requestFullAccessToEvents() }
        guard allowed else { throw IntegrationImportError.message("Access is off. You can enable it for Oracle in iPhone Settings.") }
        calendars = events.calendars(for: provider == .reminders ? .reminder : .event).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }
    func items(_ provider: IntegrationProvider, selected: Set<String>, now: Date = Date()) async throws -> [IntegrationItem] {
        let chosen = calendars.filter { selected.contains($0.calendarIdentifier) }
        guard !chosen.isEmpty else { throw IntegrationImportError.message("Choose at least one list.") }
        if provider == .reminders {
            let reminders: [EKReminder] = await withCheckedContinuation { continuation in
                events.fetchReminders(matching: events.predicateForReminders(in: chosen)) { continuation.resume(returning: $0 ?? []) }
            }
            guard reminders.count <= 5000 else { throw IntegrationImportError.message("Choose fewer lists for this import.") }
            return reminders.map { reminder in
                let due = reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
                let text = [reminder.title, reminder.notes, due.map { "Due: \($0.ISO8601Format())" }, reminder.isCompleted ? "Completed" : nil].compactMap { $0 }.joined(separator: "\n")
                return IntegrationItem(id: IntegrationLibrary.digest(provider.rawValue + reminder.calendarItemIdentifier), title: reminder.title ?? "Reminder", text: text, source: reminder.calendar.title, date: due)
            }
        }
        let from = Calendar.current.date(byAdding: .year, value: -1, to: now) ?? now
        let to = Calendar.current.date(byAdding: .day, value: 90, to: now) ?? now
        let matches = events.events(matching: events.predicateForEvents(withStart: from, end: to, calendars: chosen))
        guard matches.count <= 5000 else { throw IntegrationImportError.message("Choose fewer calendars for this import.") }
        return matches.map { event in
            let text = [event.title, "Starts: \(event.startDate.ISO8601Format())", event.location, event.notes].compactMap { $0 }.joined(separator: "\n")
            return IntegrationItem(id: IntegrationLibrary.digest(provider.rawValue + event.calendarItemIdentifier + event.startDate.ISO8601Format()), title: event.title ?? "Event", text: text, source: event.calendar.title, date: event.startDate)
        }
    }
}
