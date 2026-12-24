import Foundation

/// A run of recorded days reaching a round length (messages page plan, B4): 7, 14, 30, 60 or 100 days in a row with a
/// scored night, counted the way the goals page counts its day streak (`StreakCalculator`, a day with a Charge score).
/// Pure. A note on the page only, never a notification, and nothing when a run breaks: a record is not a game to keep
/// up. Analysis migration required: no.
public enum DayStreakRule {
    public struct Finding: Equatable, Sendable {
        /// The round length just reached.
        public let days: Int
        /// The first day of the run; names it, so each length is told once per run.
        public let runStart: String

        public init(days: Int, runStart: String) { self.days = days; self.runStart = runStart }
    }

    public static let lengths = [7, 14, 30, 60, 100]

    /// The round length the current run stands on, if it stands on one.
    public static func evaluate(dayKeys: [String], qualified: [Bool], today: String) -> Finding? {
        let current = StreakCalculator.streaks(dayKeys: dayKeys, qualified: qualified, today: today).current
        guard lengths.contains(current) else { return nil }
        // The run ends today, or yesterday while today has no score yet (`StreakCalculator`'s grace).
        let todayScored = zip(dayKeys, qualified).contains { $0.0 == today && $0.1 }
        let end = todayScored ? today : HealthspanWindow.dayKey(today, plus: -1)
        return Finding(days: current, runStart: HealthspanWindow.dayKey(end, plus: -(current - 1)))
    }
}
