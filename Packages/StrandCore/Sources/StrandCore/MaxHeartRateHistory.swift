import Foundation
import StrandAnalytics
import WhoopStore

/// Applying the max heart rate to days already scored, on the wearer's request.
///
/// A changed max heart rate takes effect from the day the pass notices it and never moves an earlier day
/// (`DailyAnalysis.hrmaxByDay`): last month was lived at last month's value. That is right for a real change in
/// fitness and wrong for a correction. A wearer whose value was simply wrong saw their recent workouts keep Effort
/// and zones from the wrong number, with no way to repair them (tester report 2026-11-30). This puts the current
/// value over the recent window instead: every journal entry inside it gives way to one entry on its first day,
/// so each of those days resolves to the current value, its signature no longer matches and the next pass scores
/// it again. Days before the window keep what they were scored with.
public enum MaxHeartRateHistory {
    /// The window a correction reaches back over, the same 21 days as the manual recalculation that follows it.
    public static let recentDays = 21

    /// The first day of the window ending on the day of `now`, as the pass keys its days.
    public static func firstDay(now: Date, offsetSec: Int, days: Int = recentDays) -> String {
        let midnight = DailyAnalysis.midnightLocal(Int(now.timeIntervalSince1970), offsetSec: offsetSec)
        return AnalyticsEngine.dayString(midnight - (max(1, days) - 1) * 86_400, offsetSec: offsetSec)
    }

    /// The journal once `value` holds from `fromDay`: entries before it stay, every entry on or after it is
    /// replaced by one entry on `fromDay`.
    public static func rewritten(journal: [(day: String, value: Int)], fromDay: String,
                                 value: Int) -> [(day: String, value: Int)] {
        journal.filter { $0.day < fromDay } + [(day: fromDay, value: value)]
    }

    /// Writes `rewritten` for the strap's computed rows. The new entry goes in first and the later ones are removed
    /// after it, so a store that refuses halfway leaves days resolving to the new value or to a value they already
    /// had, never to an older entry from before the window. False when the store refused.
    @MainActor
    public static func apply(store: WhoopStore, deviceId: String, value: Int, fromDay: String) async -> Bool {
        let computedId = deviceId + "-noop"
        let key = DailyAnalysis.hrmaxEffectiveKey
        guard let inWindow = try? await store.metricSeries(deviceId: computedId, key: key,
                                                             from: fromDay, to: "9999-12-31") else { return false }
        let entry = MetricPoint(day: fromDay, key: key, value: Double(value))
        guard (try? await store.upsertMetricSeries([entry], deviceId: computedId)) != nil else { return false }
        for point in inWindow where point.day != fromDay {
            guard (try? await store.deleteMetricSeriesPoint(deviceId: computedId, day: point.day, key: key)) != nil
            else { return false }
        }
        return true
    }
}

extension DailyAnalysis {
    /// Puts the current max heart rate over the last 21 days (`MaxHeartRateHistory`) and recalculates them.
    public func applyMaxHeartRateToRecentDays(now: Date = Date()) async -> Bool {
        guard let store = await repo.storeHandle() else { return false }
        let fromDay = MaxHeartRateHistory.firstDay(now: now, offsetSec: TimeZone.current.secondsFromGMT())
        guard await MaxHeartRateHistory.apply(store: store, deviceId: deviceId, value: profile.hrMaxOverride,
                                              fromDay: fromDay) else { return false }
        return await manuallyReanalyzeRecent()
    }
}
