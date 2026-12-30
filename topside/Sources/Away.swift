import Foundation

/// How long a session can be snoozed.
enum Snooze: String, CaseIterable {
    case hour = "1 hour", hours = "3 hours", tomorrow = "Tomorrow"

    /// Tomorrow is the next morning at 9. A day ends at 5 in the morning, so late at night that is the same date.
    func end(_ now: Date = Date(), _ cal: Calendar = .current) -> Date {
        switch self {
        case .hour: return now.addingTimeInterval(3600)
        case .hours: return now.addingTimeInterval(3 * 3600)
        case .tomorrow:
            let next = cal.date(byAdding: .day, value: 1, to: dayStart(now, cal))!
            return cal.date(bySettingHour: 9, minute: 0, second: 0, of: next)!
        }
    }
}

/// A session taken off Needs you: removed, or snoozed until a time. It counts until the session does something new.
struct Away: Codable, Equatable {
    var at: Date
    var until: Date?
    var told = false        // the note that the snooze is over was shown

    func isOver(_ now: Date) -> Bool { until.map { $0 <= now } ?? false }
    /// Whether something that came up at `asked` stays hidden.
    func hides(_ asked: Date, _ now: Date = Date()) -> Bool { asked <= at && !isOver(now) }

    /// The session as the board shows it, or nil when this no longer counts. `newest` is its latest open prompt.
    func applied(to s: Session, newest: Date? = nil, now: Date = Date()) -> Session? {
        guard s.state != .working, max(s.asked ?? s.since, newest ?? .distantPast) <= at else { return nil }
        var s = s
        if until == nil, s.state != .needsYou, s.away == nil { return s }      // too old to need you by now
        if isOver(now) {
            guard now.timeIntervalSince(until!) < 86400 else { return nil }
            s.state = .needsYou; s.away = nil         // for a day, also when the question is older than that by now
        } else {
            s.state = .idle; s.away = self; s.ask = nil; s.asksMore = 0
        }
        return s
    }
}
