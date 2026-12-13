import AppKit
import EventKit

/// Calendar, reminders and the browser. Access is asked for when a tool first needs it.
@MainActor
final class SystemExecutor: ActionExecutor {
    private let store = EKEventStore()

    func destination(for action: AssistantAction) async throws -> String? {
        switch action {
        case .reminder:
            try await allowReminders()
            return try reminderList().title
        case .event:
            try await allowEvents()
            return try eventCalendar().title
        case .open:
            return nil
        }
    }

    func run(_ action: AssistantAction) async throws {
        switch action {
        case .reminder(let title, let notes, let due):
            let reminder = EKReminder(eventStore: store)
            reminder.title = title
            reminder.notes = notes.isEmpty ? nil : notes
            reminder.calendar = try reminderList()
            if let due {
                let calendar = Calendar(identifier: .gregorian)
                reminder.dueDateComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: due)
                reminder.addAlarm(EKAlarm(absoluteDate: due))
            }
            try store.save(reminder, commit: true)
        case .event(let title, let start, let end, let notes):
            let event = EKEvent(eventStore: store)
            event.title = title
            event.startDate = start
            event.endDate = end
            event.notes = notes.isEmpty ? nil : notes
            event.calendar = try eventCalendar()
            try store.save(event, span: .thisEvent)
        case .open(let url):
            guard NSWorkspace.shared.open(url) else { throw ActionError.notOpened }
        }
    }

    func events(from start: Date, to end: Date) async throws -> [String] {
        try await allowEvents()
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .prefix(40)
            .map { event in
                let title = ActionInput.clean(event.title ?? "", limit: 80)
                if event.isAllDay { return "\(ActionInput.shown(event.startDate).prefix(while: { $0 != " " })) 終日 \(title)" }
                return "\(ActionInput.shown(event.startDate)) - \(ActionInput.shown(event.endDate).suffix(5)) \(title)"
            }
    }

    private func allowEvents() async throws {
        guard try await store.requestFullAccessToEvents() else { throw ActionError.denied("カレンダー") }
    }

    private func allowReminders() async throws {
        guard try await store.requestFullAccessToReminders() else { throw ActionError.denied("リマインダー") }
    }

    private func eventCalendar() throws -> EKCalendar {
        guard let calendar = store.defaultCalendarForNewEvents else { throw ActionError.noDestination("カレンダー") }
        return calendar
    }

    private func reminderList() throws -> EKCalendar {
        guard let list = store.defaultCalendarForNewReminders() else { throw ActionError.noDestination("リスト") }
        return list
    }
}
