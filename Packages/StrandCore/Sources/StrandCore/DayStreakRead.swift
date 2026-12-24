import Foundation
import StrandAnalytics
import WhoopStore

/// Whether the run of scored days reaches a round length today (`DayStreakRule`, messages page plan B4), read from the
/// store's daily rows as the goals page counts its day streak. One read for both phones (Apple:
/// `AppModel.checkDayStreak`, Android: the core op `messages.streakCheck`).
public enum DayStreakRead {
    /// Enough history for the longest length told.
    public static let windowDays = 130

    public static func check(reader: StoreReader, now: Date = Date()) async -> DayStreakRule.Finding? {
        let today = StoreReader.localDayKey(now)
        let from = StoreReader.localDayKey(now.addingTimeInterval(-Double(windowDays) * 86_400))
        let days = StoreReader.mergeDaily(imported: await reader.unionDailyMetrics(from: from, to: today),
                                          computed: await reader.unionComputedDailyMetrics(from: from, to: today))
        return DayStreakRule.evaluate(dayKeys: days.map(\.day), qualified: days.map { $0.recovery != nil }, today: today)
    }
}
