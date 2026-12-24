import Foundation

/// Whether sleep debt is growing (messages page plan, B3). Pure: the caller hands in the night-by-night debt estimate
/// (`SleepDebt.debtSeries`, the same numbers the Sleep tab's ledger shows) and today's day key, and gets back what the
/// page should say, if anything.
///
/// - Never from one night: the debt must have grown on each of the last three nights in a row, by half an hour or more
///   in all, and stand at an hour and a half or more after the newest one.
/// - Only fresh: the newest night must have ended today or yesterday.
/// - One message per run of growing nights; a notification at most once a week, in the evening, when going to bed
///   earlier can still help. Analysis migration required: no.
public enum SleepDebtRule {
    public struct Finding: Equatable, Sendable {
        /// The debt after the newest night (minutes).
        public let debtMin: Double
        /// Nights in a row the debt grew, ending with the newest.
        public let nights: Int
        /// The wake day of the first growing night; names the run, so the page keeps one message for it.
        public let runStart: String
        /// The wake day of the newest night.
        public let lastDay: String

        public init(debtMin: Double, nights: Int, runStart: String, lastDay: String) {
            self.debtMin = debtMin; self.nights = nights; self.runStart = runStart; self.lastDay = lastDay
        }
    }

    /// Nights in a row the debt has to grow.
    public static let risingNights = 3
    /// The debt has to have grown at least this much across those nights (minutes).
    public static let minimumRiseMin = 30.0
    /// And to stand at least this high after the newest night (minutes).
    public static let minimumDebtMin = 90.0
    /// Days between two notifications.
    public static let pushGapDays = 7
    /// The notification waits for the evening (minute of the day).
    public static let eveningMinute = 20 * 60
    /// Where both phones keep the day of the last notification.
    public static let lastPushKey = "messages.sleepDebtLastPush"

    public static func evaluate(debts: [(day: String, value: Double)], today: String) -> Finding? {
        guard let last = debts.last,
              last.day == today || HealthspanWindow.dayKey(last.day, plus: 1) == today,
              last.value >= minimumDebtMin else { return nil }
        // Walk back over consecutive calendar nights while each one left more debt than the night before.
        var nights = 0
        var i = debts.count - 1
        while i > 0, HealthspanWindow.dayKey(debts[i - 1].day, plus: 1) == debts[i].day,
              debts[i].value > debts[i - 1].value {
            nights += 1
            i -= 1
        }
        guard nights >= risingNights, last.value - debts[i].value >= minimumRiseMin else { return nil }
        return Finding(debtMin: last.value, nights: nights, runStart: debts[i + 1].day, lastDay: last.day)
    }

    /// Whether a notification may go out today, a week after the last one.
    public static func mayNotify(today: String, lastNotifiedDay: String?) -> Bool {
        guard let last = lastNotifiedDay, !last.isEmpty else { return true }
        return HealthspanWindow.dayKey(last, plus: pushGapDays) <= today
    }
}
