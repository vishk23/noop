import Foundation

// SleepDebtHistory.swift — the sleep-debt estimate night by night over a chosen span, with the figures the
// Sleep page's debt subpage states in words.
//
// Pure and database-free. It does not compute debt of its own: every value is `SleepDebt.debtSeries` over the
// same credited series and need the ledger card reads, so the newest point of the history and the card's
// headline are the same number (`currentDebtMin == SleepDebt.ledger(series:needHours:).magnitudeMin`, pinned by
// a test). The whole history is run so the first night of a short span starts from its real carried debt
// rather than from zero; only the nights inside the span are returned.
//
// A night without usable sleep has no point. Points carry a segment number that changes wherever a calendar
// night is missing, so a chart can leave the gap open instead of drawing a line across nights nobody wore the
// strap.

public enum SleepDebtHistory {

    /// One night of the history.
    public struct Point: Equatable, Sendable {
        /// "yyyy-MM-dd" wake day.
        public let day: String
        /// The debt estimate after this night (minutes, zero or more).
        public let debtMin: Double
        /// Sleep credited for the night (minutes): the main night plus any naps the caller added.
        public let sleptMin: Double
        /// Consecutive nights share a segment; a missing calendar night starts the next one.
        public let segment: Int

        public init(day: String, debtMin: Double, sleptMin: Double, segment: Int) {
            self.day = day; self.debtMin = debtMin; self.sleptMin = sleptMin; self.segment = segment
        }
    }

    /// The span's history and its figures.
    public struct Summary: Equatable, Sendable {
        /// The need every night was measured against (minutes).
        public let needMin: Double
        /// Nights inside the span with usable sleep, oldest first.
        public let points: [Point]
        /// The estimate after the newest usable night in the whole series, inside the span or not. Equal to the
        /// ledger card's balance. Nil when the series holds no usable night at all.
        public let currentDebtMin: Double?
        /// Nights in the span that left no debt.
        public let nightsWithoutDebt: Int
        /// Minutes of debt cleared across the span: the sum of every night-to-night fall in the estimate,
        /// counted from the night before the span when there is one.
        public let wonBackMin: Double
        /// The shortest night in the span; the earliest one on a tie.
        public let shortestNight: Point?

        public var nightsCounted: Int { points.count }
    }

    /// The history for the `spanNights` calendar nights ending on `endDay` (inclusive).
    ///
    /// - Parameters:
    ///   - series: per-day `(day, creditedSleepMin)` rows, oldest first, as the ledger card is given them. A nil
    ///     or non-positive value is a night without usable sleep.
    ///   - needHours: the need the ledger card measures against.
    ///   - endDay: the last day of the span, normally today's key (passed in, never read from a clock here).
    ///   - spanNights: how many calendar nights the span covers; clamped to at least one.
    ///   - window: the ledger's trailing window, `SleepDebt.defaultWindowNights` unless a caller changes both.
    public static func summary(series: [(day: String, totalSleepMin: Double?)],
                               needHours: Double,
                               endDay: String,
                               spanNights: Int,
                               window: Int = SleepDebt.defaultWindowNights) -> Summary {
        let needMin = max(needHours, 0) * 60
        let startDay = HealthspanWindow.dayKey(endDay, plus: -(max(spanNights, 1) - 1))
        let debts = SleepDebt.debtSeries(series: series, needHours: needHours, window: window)
        var slept: [String: Double] = [:]
        for row in series { if let m = row.totalSleepMin, m > 0 { slept[row.day] = m } }

        var points: [Point] = []
        var previousDebt: Double?
        var previousDay: String?
        var segment = 0
        var wonBack = 0.0
        for row in debts {
            defer { previousDebt = row.value }
            guard row.day >= startDay, row.day <= endDay, let sleptMin = slept[row.day] else { continue }
            if let before = previousDebt { wonBack += max(0, before - row.value) }
            if let last = previousDay, HealthspanWindow.dayKey(last, plus: 1) != row.day { segment += 1 }
            previousDay = row.day
            points.append(Point(day: row.day, debtMin: row.value, sleptMin: sleptMin, segment: segment))
        }
        let shortest = points.reduce(nil as Point?) { best, p in
            guard let best else { return p }
            return p.sleptMin < best.sleptMin ? p : best
        }
        return Summary(needMin: needMin,
                       points: points,
                       currentDebtMin: debts.last?.value,
                       nightsWithoutDebt: points.filter { $0.debtMin <= 0 }.count,
                       wonBackMin: SleepDebt.round1(wonBack),
                       shortestNight: shortest)
    }
}
