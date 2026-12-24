import Foundation
import StrandAnalytics
import StrandCore
import WhoopStore

/// The Sleep tab's sleep-debt ledger on Android (parity plan 2.3), after `SleepModel.debtLedger` and
/// `SleepDebtLedgerCard`: the 14-night recency-weighted balance against the personalised need, separate naps
/// credited, over the same 120 days of daily rows the iPhone's cache holds (edited nights applied). Every line the
/// card shows arrives worded.
enum CoreSleepDebt {
    static let windowDays = SleepDebtRead.windowDays

    struct Output: Encodable {
        var nightCount: Int
        var balanceMin: Double
        var needMin: Double
        var magnitudeMin: Double
        var isDebt: Bool
        var onTarget: Bool
        var deltas: [Double]
        var headline: String
        var tag: String
        var read: String
        var balanceText: String
        var needText: String
        /// "positive", "warning" or "critical" (`debtBalanceColor`).
        var tone: String
    }

    static func read(reader: StoreReader, now: Date = Date()) async -> Output {
        let i = await SleepDebtRead.inputs(reader: reader, now: now)
        return output(SleepDebt.ledger(series: i.series, needHours: i.needHours))
    }

    /// `SleepDebtLedgerCard`'s wording and colour.
    static func output(_ ledger: SleepDebtLedger) -> Output {
        let onTarget = ledger.magnitudeMin < SleepDebt.onTargetBandMin
        let nights = ledger.nightCount
        let span = nights == 1 ? String(localized: "the last night") : String(localized: "the last \(nights) nights")
        let read: String
        if onTarget || !ledger.isDebt {
            read = String(localized: "You've effectively met your current sleep need across \(span).")
        } else {
            let mag = duration(ledger.magnitudeMin)
            read = String(localized: "Sleep about \(mag) more than your need tonight and this debt is gone. Short nights from longer ago count for less than recent ones.")
        }
        let tone = onTarget || !ledger.isDebt ? "positive" : (ledger.magnitudeMin < 180 ? "warning" : "critical")
        return Output(nightCount: nights, balanceMin: ledger.balanceMin, needMin: ledger.needMin,
                      magnitudeMin: ledger.magnitudeMin, isDebt: ledger.isDebt, onTarget: onTarget,
                      deltas: ledger.nights.map(\.deltaMin),
                      headline: onTarget ? String(localized: "On target") : duration(ledger.magnitudeMin),
                      tag: !onTarget && ledger.isDebt ? String(localized: "sleep debt") : String(localized: "balanced"),
                      read: read, balanceText: signed(ledger.balanceMin), needText: duration(ledger.needMin), tone: tone)
    }

    /// `debtSigned`: "+1:20 h", "−2:10 h", "0:00 h".
    static func signed(_ minutes: Double) -> String {
        if abs(minutes) < 1 { return duration(0) }
        return "\(minutes >= 0 ? "+" : "−")\(duration(abs(minutes)))"
    }

    /// `SleepDebtLedgerCard(bare:)`'s lengths: "0:34 h", "8:00 h", as the Sleep tab writes every length (owner,
    /// 2026-11-28), and the estimate stated without the "≈" mark, as the new design states it on the iPhone.
    static func duration(_ minutes: Double) -> String {
        let m = max(0, Int(minutes.rounded()))
        // The catalogue's "%@ h", so a Russian wearer reads "ч" and a Chinese one "小时".
        let clock = "\(m / 60):\(String(format: "%02d", m % 60))"
        return String(localized: "\(clock) h")
    }
}
