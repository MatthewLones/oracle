import EventKit
import EventKitUI
import SwiftUI

/// The system owns calendar access, calendar selection and the final save.
/// Opening or cancelling this editor never changes Tribe attendance.
struct EventCalendarEditor: UIViewControllerRepresentable {
    let event: TribeEvent
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(close: { dismiss() }) }
    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let calendarEvent = EKEvent(eventStore: store)
        calendarEvent.title = event.title
        calendarEvent.notes = event.details
        calendarEvent.location = event.placeName
        calendarEvent.startDate = event.startDate
        calendarEvent.endDate = event.endDate ?? event.startDate.addingTimeInterval(3600)
        calendarEvent.timeZone = TimeZone(identifier: event.timeZoneID) ?? .current
        let editor = EKEventEditViewController()
        editor.eventStore = store
        editor.event = calendarEvent
        editor.editViewDelegate = context.coordinator
        return editor
    }
    func updateUIViewController(_ uiViewController: EKEventEditViewController, context: Context) { }
    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let close: () -> Void
        init(close: @escaping () -> Void) { self.close = close }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            // No saved ID is inferred from out-of-process editor state. A
            // second export is another explicit system-editor confirmation.
            close()
        }
    }
}
