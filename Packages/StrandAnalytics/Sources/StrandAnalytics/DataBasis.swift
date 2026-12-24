import Foundation

// DataBasis.swift — how much stored data stands behind a measure's figure.
//
// Pure and database-free. A trend drawn from four readings looks the same as one drawn from ninety, so
// every measure on Trends and in All measures carries one quiet line saying how much it rests on. The
// count and the wording rule live here, once, so the two pages (and Android later) cannot phrase the same
// basis differently.

public struct DataBasis: Equatable, Sendable {

    /// What the line says.
    public enum Phrase: Equatable, Sendable {
        /// Nothing stored in the window: the page says so instead of drawing an empty curve.
        case nothingYet
        /// A plain count of days (or nights) with a value.
        case count(Int)
        /// In how many calendar weeks of the window the measure was taken at least once. Used for longer
        /// windows, where regularity says more than a large raw count.
        case weeks(measured: Int, of: Int)
    }

    /// Distinct days with a value inside the window.
    public let days: Int
    /// Calendar weeks of the window holding at least one of those days (0 when only a count was known).
    public let weeksMeasured: Int
    /// Calendar weeks the window touches (0 when only a count was known).
    public let weeksInWindow: Int
    public let phrase: Phrase

    public init(days: Int, weeksMeasured: Int, weeksInWindow: Int, phrase: Phrase) {
        self.days = days; self.weeksMeasured = weeksMeasured
        self.weeksInWindow = weeksInWindow; self.phrase = phrase
    }

    /// From this many calendar weeks on the window is described in weeks ("in 18 of 26 weeks").
    /// Shorter windows say a plain count, where weeks would be too coarse to tell anything.
    public static let weeksPhraseMinimumWeeks = 8

    /// The basis of one measure from the day keys ("yyyy-MM-dd") of its stored daily values.
    ///
    /// - Parameters:
    ///   - dayKeys: the measure's days with a value; duplicates and unreadable keys are ignored.
    ///   - today: the window's last day, from the caller's one clock.
    ///   - windowDays: the window length ending on `today`; nil means all history, starting at the
    ///     earliest day held.
    ///   - firstWeekday: 1 = Sunday … 7 = Saturday, the wearer's week start.
    public static func count<S: Sequence>(dayKeys: S, today: String, windowDays: Int?,
                                          firstWeekday: Int) -> DataBasis where S.Element == String {
        guard let end = ActivityHeatmap.epochDay(today) else { return empty }
        var held = Set<Int>()
        for key in dayKeys {
            if let e = ActivityHeatmap.epochDay(key), e <= end { held.insert(e) }
        }
        let start: Int
        if let windowDays, windowDays > 0 {
            start = end - (windowDays - 1)
            held = held.filter { $0 >= start }
        } else if let earliest = held.min() {
            start = earliest
        } else {
            return empty
        }
        guard !held.isEmpty else { return empty }

        let week = { (e: Int) -> Int in weekIndex(epochDay: e, firstWeekday: firstWeekday) }
        let weeksInWindow = week(end) - week(start) + 1
        let weeksMeasured = Set(held.map(week)).count
        let phrase: Phrase = weeksInWindow >= weeksPhraseMinimumWeeks
            ? .weeks(measured: weeksMeasured, of: weeksInWindow)
            : .count(held.count)
        return DataBasis(days: held.count, weeksMeasured: weeksMeasured, weeksInWindow: weeksInWindow,
                         phrase: phrase)
    }

    /// The basis when only the number of readings is known (a summary that carries values without their
    /// days). Always a plain count.
    public static func count(readings: Int) -> DataBasis {
        readings <= 0 ? empty
            : DataBasis(days: readings, weeksMeasured: 0, weeksInWindow: 0, phrase: .count(readings))
    }

    public static let empty = DataBasis(days: 0, weeksMeasured: 0, weeksInWindow: 0, phrase: .nothingYet)

    /// Measures taken from the night's sleep, counted as nights rather than days on screen.
    public static func isNightly(key: String) -> Bool {
        nightlyKeys.contains(key) || key.hasPrefix("sleep_")
    }

    private static let nightlyKeys: Set<String> = [
        "rest", "recovery", "hrv", "rhr", "resp_rate", "spo2", "skin_temp", "in_bed_min",
        "restorative_min", "restorative_pct", "hours_vs_needed_pct",
    ]

    /// A running week number: equal for two days in the same calendar week under `firstWeekday`.
    static func weekIndex(epochDay e: Int, firstWeekday: Int) -> Int {
        // Epoch day 0 (1970-01-01) is a Thursday: Sunday-based weekday 4.
        let sundayBased = ((e + 4) % 7 + 7) % 7
        let fw = min(max(firstWeekday, 1), 7) - 1
        let since = (sundayBased - fw + 7) % 7
        let weekStart = e - since
        // floor division so days before 1970 still group correctly
        return weekStart >= 0 ? weekStart / 7 : -((-weekStart + 6) / 7)
    }
}
