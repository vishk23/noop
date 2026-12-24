import Foundation
import WhoopStore

// WearCalendar.swift — which days the strap was worn, and which of those were active.
//
// Pure and database-free over tables the app already stores: the daily metrics row of each day and the days
// a workout started on. No raw samples are read, so the calendar costs nothing when it opens. The second
// view of the Trends calendar draws exactly this classification.

public enum WearCalendar {

    public enum State: String, Equatable, Sendable {
        /// No strap data stored for the day.
        case notWorn
        /// Strap data stored for the day (a scored night, a day's effort, heart readings or coverage).
        case worn
        /// Worn, with a workout or clearly more movement than a sitting day.
        case wornActive
    }

    public struct Day: Equatable, Sendable {
        public let day: String
        public let state: State
        public init(day: String, state: State) { self.day = day; self.state = state }
    }

    /// Steps from which a day counts as clearly moving. 7,500 is the lower edge of the "somewhat active"
    /// band in the commonly used step-count classification (Tudor-Locke and Bassett, 2004), so a day at
    /// or above it is more than an ordinary seated day.
    public static let activeSteps = 7_500

    /// Whether the day's stored row carries anything the strap measured.
    public static func isWorn(_ d: DailyMetric) -> Bool {
        d.recovery != nil || d.strain != nil || d.avgHrv != nil || d.restingHr != nil
            || d.totalSleepMin != nil || (d.energyCoverageSeconds ?? 0) > 0
    }

    /// One day's state from its stored row (nil when none is stored) and whether a workout started on it.
    /// A workout on a day without strap data stays `notWorn`: the calendar is about wearing the strap.
    public static func state(_ d: DailyMetric?, hadWorkout: Bool) -> State {
        guard let d, isWorn(d) else { return .notWorn }
        let moved = hadWorkout || (d.exerciseCount ?? 0) > 0 || (d.steps ?? 0) >= activeSteps
        return moved ? .wornActive : .worn
    }

    /// Every calendar day from `from` through `through` (both "yyyy-MM-dd"), oldest first, each with its
    /// state. Days without a stored row are `notWorn`. Empty when the bounds cannot be read or run backwards.
    public static func days(from: String, through: String, metrics: [DailyMetric],
                            workoutDays: Set<String>) -> [Day] {
        guard let start = ActivityHeatmap.epochDay(from), let end = ActivityHeatmap.epochDay(through),
              start <= end else { return [] }
        let byDay = Dictionary(metrics.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
        return (start...end).map { e in
            let key = ActivityHeatmap.civilDay(e)
            return Day(day: key, state: state(byDay[key], hadWorkout: workoutDays.contains(key)))
        }
    }

    /// How many days fall in each state.
    public struct Tally: Equatable, Sendable {
        public let worn: Int
        public let active: Int
        public let notWorn: Int
        /// Days worn at all, active ones included.
        public var wornTotal: Int { worn + active }
        public init(worn: Int, active: Int, notWorn: Int) {
            self.worn = worn; self.active = active; self.notWorn = notWorn
        }
    }

    public static func tally(_ days: [Day]) -> Tally {
        var worn = 0, active = 0, none = 0
        for d in days {
            switch d.state {
            case .worn: worn += 1
            case .wornActive: active += 1
            case .notWorn: none += 1
            }
        }
        return Tally(worn: worn, active: active, notWorn: none)
    }
}
