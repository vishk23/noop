import Foundation
import StrandAnalytics
import WhoopStore

/// The sleep-debt inputs read from the store, the way the Sleep tab's ledger reads them: 120 days of daily rows with
/// edited nights applied, separate naps credited, measured against the newest night's stored need. One read for the
/// Android ledger card (`CoreSleepDebt`) and for the messages page on both phones (`SleepDebtRule`, plan B3).
public enum SleepDebtRead {
    public static let windowDays = 120

    public struct Inputs: Sendable {
        /// Per-day `(day, credited sleep minutes)`, oldest first.
        public let series: [(day: String, totalSleepMin: Double?)]
        public let needHours: Double
    }

    public static func inputs(reader: StoreReader, now: Date = Date(),
                              offsetSec: Int = TimeZone.current.secondsFromGMT()) async -> Inputs {
        let nowTs = Int(now.timeIntervalSince1970)
        let from = StoreReader.localDayKey(now.addingTimeInterval(-Double(windowDays) * 86_400))
        let to = StoreReader.localDayKey(now.addingTimeInterval(86_400))
        let sessions = await reader.allSleepSessions(from: nowTs - (windowDays + 1) * 86_400, to: nowTs + 86_400)
        let days = StoreReader.applyingEditedSleepSessions(sessions, to: StoreReader.mergeDaily(
            imported: await reader.unionDailyMetrics(from: from, to: to),
            computed: await reader.unionComputedDailyMetrics(from: from, to: to),
            userEditedDays: StoreReader.userEditedDays(sessions)))
        let habitual = await reader.habitualMidsleepSec(from: nowTs - 4000 * 86_400, to: nowTs + 86_400, offsetSec: offsetSec)
        // `SleepModel.napSleepMinutesByDay`: asleep minutes outside each day's main-night group.
        var naps: [String: Double] = [:]
        for blocks in SleepNight.days(sessions) {
            guard let endTs = blocks.first?.endTs else { continue }
            let main = Set(SleepNight.mainGroup(blocks, offsetSec: offsetSec, habitualMidsleepSec: habitual).map(\.startTs))
            naps[StoreReader.localDayKey(Date(timeIntervalSince1970: TimeInterval(endTs)))] = blocks
                .filter { !main.contains($0.startTs) }
                .reduce(0) { $0 + SleepNight.asleepMinutes($1.stagesJSON, effectiveStartTs: $1.effectiveStartTs) }
        }
        // The newest night's stored need (AI-34), the one its Rest was scored with and the iPhone's Sleep screen
        // measures the ledger against (`SleepModel.currentNeedMin`).
        let traits = await reader.restTraits(from: from, to: to)
        let needHours = (days.map(\.day).max().map { traits.inputs(forDay: $0) }
            ?? AnalyticsEngine.Rest.Inputs.coldStart).needHours
        return Inputs(series: days.map { (day: $0.day, totalSleepMin: SleepDebt.creditedSleepMin(
                                              mainSleepMin: $0.totalSleepMin, napSleepMin: naps[$0.day] ?? 0)) },
                      needHours: needHours)
    }

    /// Whether sleep debt is growing (`SleepDebtRule`), from the same estimate the ledger shows.
    public static func check(reader: StoreReader, now: Date = Date()) async -> SleepDebtRule.Finding? {
        let i = await inputs(reader: reader, now: now)
        return SleepDebtRule.evaluate(debts: SleepDebt.debtSeries(series: i.series, needHours: i.needHours),
                                      today: StoreReader.localDayKey(now))
    }
}
