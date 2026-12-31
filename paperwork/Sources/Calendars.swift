import EventKit

/// Meetings from the Mac's own calendar. Nothing is read until it is switched on.
enum Calendars {
    static let store = EKEventStore()
    static var isAllowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    static var wasRefused: Bool { [.denied, .restricted, .writeOnly].contains(EKEventStore.authorizationStatus(for: .event)) }

    static func ask(_ done: @escaping (Bool) -> Void) { store.requestFullAccessToEvents { ok, _ in DispatchQueue.main.async { done(ok) } } }
    static func names() -> [(id: String, name: String, account: String)] {
        store.calendars(for: .event).filter { $0.type != .birthday }.map { ($0.calendarIdentifier, $0.title, $0.source.title) }.sorted { ($0.2, $0.1) < ($1.2, $1.1) }
    }
    /// Without whole days, meetings that were declined and ones that haven't happened yet.
    static func meetings(from: Day, to: Day, chosen: Set<String>, now: Date = Date()) -> [Meeting] {
        let list = store.calendars(for: .event).filter { chosen.contains($0.calendarIdentifier) }
        guard isAllowed, !list.isEmpty else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: from.date, end: to.adding(1).date, calendars: list)).compactMap { e in
            guard !e.isAllDay, e.status != .canceled, e.endDate <= now, let t = e.title, !t.isEmpty,
                  e.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined else { return nil }
            return Meeting(id: e.eventIdentifier ?? t, title: t, start: e.startDate, end: e.endDate, calendar: e.calendar.title)
        }
    }
}
