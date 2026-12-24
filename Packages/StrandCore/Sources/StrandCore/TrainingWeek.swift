import Foundation
import StrandAnalytics
import StrandTraining

// MARK: - One training week (Training Load plan §9.3 Paket 1, §9.7 Q76)
//
// The week strip in the Training tab and the coming-load calendar on Training Load show the same week: what is
// planned on each day, what was done, each lane's load against the wearer's usual, and how far "enough?" has come.
// Two screens building that week on their own is how they would come to disagree, so both read this one struct.
// Its inputs are the ones the other readers already use: `PlannedWeek` for the plan, the lanes' own daily series
// and `LaneEngine` readings for the load and the usual, the stored `active_min_*` series for the WHO minutes, and
// the guidance's `EnoughWeek` for "enough?". Nothing here is stored.

/// One week of training as every surface shows it.
public struct TrainingWeek: Equatable, Sendable {
    /// One session that happened, in the lane it loads.
    public struct Session: Equatable, Sendable, Codable {
        public let id: String
        public let day: String
        public let lane: TrainingLaneKind
        /// The stored, language-stable sport label (the screens localise it).
        public let sport: String
        public let startTs: Int
        public let minutes: Int
        /// The session's load in its lane's unit; nil for a cardio session the heart rate could not price.
        public let load: Double?

        public init(id: String, day: String, lane: TrainingLaneKind, sport: String, startTs: Int, minutes: Int,
                    load: Double?) {
            self.id = id; self.day = day; self.lane = lane; self.sport = sport; self.startTs = startTs
            self.minutes = minutes; self.load = load
        }
    }

    /// One day of the week.
    public struct Day: Equatable, Sendable {
        public let day: String
        public let weekday: TrainingWeekday
        public let isToday: Bool
        /// A day that has not happened yet: no load, no minutes, only the plan.
        public let isFuture: Bool
        /// Everything planned, in `PlannedWeek`'s precedence.
        public let planned: [PlannedDay]
        /// The entry a surface names as the day's session (`PlannedWeek.Day.primary`).
        public let primary: PlannedDay?
        public let done: [Session]
        /// The day's strength load (weighted sets), zero on a day without lifting; nil for a future day.
        public let strengthLoad: Double?
        /// The day's cardio load (TRIMP); nil for a future day or a day the heart rate could not price.
        public let cardioLoad: Double?
        /// Moderate-equivalent WHO minutes the day added to "enough?" (`EnoughWeek.minutesByDay`), so the days add
        /// up to the week's total; the stored series when "enough?" did not break the week down. Nil when the day was
        /// not scored (or is ahead).
        public let whoMinutes: Int?
    }

    /// One lane against the wearer's usual, read on the week's reading day with the same `LaneEngine` reading the
    /// Training Load page shows.
    public struct LaneUsual: Equatable, Sendable {
        public let lane: TrainingLaneKind
        public let readingDay: String
        public let band: RelativeLoadBand?
        public let guardState: LaneGuard
        /// The usual range of one day's load in the lane (the band's "usual" edges over the baseline's daily mean),
        /// the zone the calendar draws behind each day. Nil while there is no comparison or while learning.
        public let usualLowPerDay: Double?
        public let usualHighPerDay: Double?
        /// "Getting to know you, day n of 28" (Q10); nil once the usual is established.
        public let learningDay: Int?
        /// Building, peak or an easy week (Q7); nil when there is none.
        public let phase: LanePhase?

        public init(lane: TrainingLaneKind, reading: LaneReading) {
            self.lane = lane
            readingDay = reading.day
            band = reading.band
            guardState = reading.guardState
            learningDay = reading.learningDay
            phase = reading.phase
            if let thresholds = reading.thresholds, let trend = reading.trend, trend.baselinePerDay > 0 {
                usualLowPerDay = thresholds.below * trend.baselinePerDay
                usualHighPerDay = thresholds.above * trend.baselinePerDay
            } else {
                usualLowPerDay = nil
                usualHighPerDay = nil
            }
        }
    }

    public let start: String
    public let weekStart: TrainingWeekStart
    public let days: [Day]
    public let strength: LaneUsual
    public let cardio: LaneUsual
    /// "Enough?" for this week, the guidance's own `EnoughWeek` (one readout); nil without an adult target.
    public let enough: EnoughWeek?

    /// Puts the week together. Every input is what another reader already produced, so the week cannot disagree
    /// with the screen that shows the same fact.
    public static func build(planned: PlannedWeek, today: String, sessions: [Session],
                             strengthByDay: [String: Double], cardioByDay: [String: Double],
                             cardioUnknownDays: Set<String>, activeMinutes: [String: ActiveMinutesDay],
                             strengthReading: LaneReading, cardioReading: LaneReading,
                             enough: EnoughWeek?) -> TrainingWeek {
        let byDay = Dictionary(grouping: sessions, by: \.day)
        // Each day's minutes are the ones "enough?" counted that day, so the days add up to the week's total; the
        // stored series is the fallback only for a week "enough?" did not break down.
        let week = enough?.start == planned.start ? enough : nil
        let counted = week?.minutesByDay ?? [:]
        let days = planned.days.map { d -> Day in
            let future = d.day > today
            let done = (byDay[d.day] ?? []).sorted { $0.startTs < $1.startTs }
            return Day(day: d.day, weekday: d.weekday, isToday: d.day == today, isFuture: future,
                       planned: d.items, primary: d.primary, done: done,
                       strengthLoad: future ? nil : (strengthByDay[d.day] ?? 0),
                       cardioLoad: future || cardioUnknownDays.contains(d.day) ? nil : (cardioByDay[d.day] ?? 0),
                       whoMinutes: future ? nil : (counted[d.day] ?? activeMinutes[d.day]?.equivalentMinutes))
        }
        return TrainingWeek(start: planned.start, weekStart: planned.weekStart, days: days,
                            strength: LaneUsual(lane: .strength, reading: strengthReading),
                            cardio: LaneUsual(lane: .cardio, reading: cardioReading),
                            enough: week)
    }

    /// The day a lane of this week is read through: the week's last day once it is over, else the lane's own
    /// reading day (`LaneEngine.readingDay`: today once something was logged today, else yesterday). A week still
    /// ahead reads today's state.
    public static func readingDay(weekStart: String, today: String, hasActivityToday: Bool) -> String {
        let end = PlannedWeek.addDays(weekStart, 6)
        if end < today { return end }
        return LaneEngine.readingDay(today: today, hasActivityToday: hasActivityToday)
    }
}
