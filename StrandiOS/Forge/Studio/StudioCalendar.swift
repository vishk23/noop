#if os(iOS)
import EventKit
import Foundation

// The device calendar for the Training Studio (decision S7): only busy times are read, never a title, a place or
// anyone's name, and nothing is written. The busy times go into the solver's request (`StudioRequest.busy`), so a
// session lands where the day is free; they are never stored and never sent to the coach as anything but times.
//
// Analysis migration required: no.

enum StudioCalendar {
    /// Busy intervals by day (yyyy-MM-dd, minutes from midnight) for `days` days from `startDay`, or nil when the
    /// wearer did not allow calendar access. All-day and free events do not block time.
    static func busy(from startDay: String, days: Int) async -> [String: [ClosedRange<Int>]]? {
        let store = EKEventStore()
        guard (try? await store.requestFullAccessToEvents()) == true else { return nil }
        let calendar = Calendar.current
        guard let start = StudioCalendarDay.date(startDay),
              let end = calendar.date(byAdding: .day, value: days, to: start) else { return [:] }
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
        var out: [String: [ClosedRange<Int>]] = [:]
        for event in events where !event.isAllDay && event.availability != .free {
            var cursor = max(event.startDate, start)
            let last = min(event.endDate, end)
            // An event across midnight blocks the end of one day and the start of the next.
            while cursor < last {
                let dayStart = calendar.startOfDay(for: cursor)
                guard let next = calendar.date(byAdding: .day, value: 1, to: dayStart) else { break }
                let from = Int(cursor.timeIntervalSince(dayStart) / 60)
                let to = Int(min(last, next).timeIntervalSince(dayStart) / 60)
                if to > from { out[StudioCalendarDay.key(dayStart), default: []].append(from...to) }
                cursor = next
            }
        }
        return out
    }
}

/// Day keys as the Studio writes them, in the wearer's own time zone (the calendar's).
enum StudioCalendarDay {
    private static func formatter() -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    static func date(_ day: String) -> Date? { formatter().date(from: day) }
    static func key(_ date: Date) -> String { formatter().string(from: date) }
}
#endif
