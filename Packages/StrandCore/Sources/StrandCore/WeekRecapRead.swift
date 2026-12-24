import Foundation
import StrandAnalytics
import WhoopStore

/// The weekly review read from the store's daily rows (`WeekRecapRule`, messages page plan B5). One read for both
/// phones (Apple: `AppModel.checkWeekRecap`, Android: the core op `messages.weekRecap`).
public enum WeekRecapRead {
    public static func check(reader: StoreReader, now: Date = Date(), firstWeekday: Int) async -> WeekRecapRule.Finding? {
        let today = StoreReader.localDayKey(now)
        let from = StoreReader.localDayKey(now.addingTimeInterval(-15 * 86_400))
        let days = StoreReader.mergeDaily(imported: await reader.unionDailyMetrics(from: from, to: today),
                                          computed: await reader.unionComputedDailyMetrics(from: from, to: today))
        return WeekRecapRule.evaluate(days.map { .init(day: $0.day, sleepMin: $0.totalSleepMin, charge: $0.recovery,
                                                       steps: $0.steps.map(Double.init)) },
                                      today: today, firstWeekday: firstWeekday)
    }
}
