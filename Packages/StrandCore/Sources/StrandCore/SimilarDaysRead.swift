import Foundation
import StrandAnalytics
import WhoopStore

/// "Days like these" read from the store (plan 2026-12-12, package 4), one read for both phones. A night is its
/// figures from the daily rows: sleep length, deep and REM share, disturbances, resting heart rate, HRV, skin
/// temperature and breathing. Its neighbours are the wearer's own past nights that looked most like it, never the
/// fortnight around it; what came after them is the next morning's Charge and what the journal said the evening before.
/// Shown only from sixty days of history and eight good neighbours (`SimilarDays`). Checked on the owner's data
/// (2026-12-12, 100 nights): the neighbours' mean Charge missed the night's own Charge by 13.5 points on average, the
/// plain mean of all nights by 19.7, so the neighbours track a varying night rather than echo one.
public enum SimilarDaysRead {
    public static let nightDimensions: [SimilarDays.Dimension] = [
        .init("sleepMin", weight: 1.5), .init("deepShare"), .init("remShare"), .init("disturbances", weight: 0.5),
        .init("restingHR", weight: 1.5), .init("hrv", weight: 1.5), .init("skinTemp", weight: 0.5),
        .init("respRate", weight: 0.5),
    ]

    /// How much history a read looks at: two years is plenty of nights and stays a quick read.
    static let lookbackDays = 730
    /// Nights this close to the one in question share its week and say little about it.
    static let excludeAroundDays = 7

    public struct Night: Equatable, Sendable {
        public let day: String
        public let distance: Double
        /// Charge the morning after that night (its own day row).
        public let charge: Double?
        /// The journal's yes-answers of the day before that night.
        public let eveningBefore: [String]

        public init(day: String, distance: Double, charge: Double?, eveningBefore: [String]) {
            self.day = day
            self.distance = distance
            self.charge = charge
            self.eveningBefore = eveningBefore
        }
    }

    public struct Finding: Equatable, Sendable {
        public let day: String
        public let nights: [Night]
        /// Mean Charge after the neighbours and how many had one.
        public let chargeAfter: (mean: Double, count: Int)?
        /// What the journal said the evening before, counted once per night, most frequent first; only what came
        /// clearly more often than on the wearer's usual evenings (`moreOftenThanUsual`), so a daily habit is no finding.
        public let eveningBefore: [SimilarDays.Outcome]
        /// How many of the neighbours had any journal answer that evening.
        public let journalNights: Int

        public init(day: String, nights: [Night], chargeAfter: (mean: Double, count: Int)?,
                    eveningBefore: [SimilarDays.Outcome], journalNights: Int) {
            self.day = day
            self.nights = nights
            self.chargeAfter = chargeAfter
            self.eveningBefore = eveningBefore
            self.journalNights = journalNights
        }

        public static func == (a: Finding, b: Finding) -> Bool {
            a.day == b.day && a.nights == b.nights && a.chargeAfter?.mean == b.chargeAfter?.mean
                && a.chargeAfter?.count == b.chargeAfter?.count && a.eveningBefore == b.eveningBefore
                && a.journalNights == b.journalNights
        }
    }

    /// A daily row as the night's figures, in the order of `nightDimensions`; nil when it has no sleep.
    public static func nightRow(_ d: DailyMetric) -> SimilarDays.Row? {
        guard let sleep = d.totalSleepMin, sleep > 0 else { return nil }
        return SimilarDays.Row(key: d.day, values: [
            sleep, d.deepMin.map { $0 / sleep }, d.remMin.map { $0 / sleep }, d.disturbances.map(Double.init),
            d.restingHr.map(Double.init), d.avgHrv, d.skinTempDevC, d.respRateBpm,
        ])
    }

    /// The nights like the one that ended on `day`, from rows and journal answers the caller read. Pure.
    /// `charge` is the resolved Charge by day (`exploreSeries`), which screens show; a day missing from it falls back to
    /// the row's own column (review B10).
    public static func nights(like day: String, rows: [DailyMetric], journal: [JournalEntry],
                              charge: [String: Double] = [:], calendar: Calendar = .current) -> Finding? {
        let byDay = Dictionary(rows.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        func chargeOf(_ day: String) -> Double? { charge[day] ?? byDay[day]?.recovery }
        guard let target = byDay[day].flatMap(nightRow) else { return nil }
        let history = rows.compactMap(nightRow).filter { $0.key < day || $0.key > day }
        let near = Set((-excludeAroundDays...excludeAroundDays).compactMap { shift(day, by: $0, calendar: calendar) })
        let found = SimilarDays.goodNeighbors(of: target, in: history, dimensions: nightDimensions,
                                              exclude: { near.contains($0.key) })
        guard !found.isEmpty else { return nil }
        var answers: [String: [String]] = [:]
        for entry in journal where entry.answeredYes {
            answers[entry.day, default: []].append(entry.question)
        }
        func evening(_ night: String) -> [String] {
            shift(night, by: -1, calendar: calendar).flatMap { answers[$0] }.map { Array(Set($0)).sorted() } ?? []
        }
        let counted = SimilarDays.outcomes(of: found, evening)
        // The usual evening: over every night of the history, how often each answer came the evening before. Both
        // shares count every night, with or without a journal: counting only evenings with one would hide a finding
        // from someone who writes only on the evenings that matter (a drink, say).
        var usual: [String: Int] = [:]
        for night in history { for label in evening(night.key) { usual[label, default: 0] += 1 } }
        let moreOften = counted.outcomes.filter { o in
            moreOftenThanUsual(count: o.count, of: found.count, usual: usual[o.label] ?? 0, of: history.count)
        }
        return Finding(
            day: day,
            nights: found.map { Night(day: $0.key, distance: $0.distance, charge: chargeOf($0.key),
                                      eveningBefore: evening($0.key)) },
            chargeAfter: SimilarDays.mean(of: found) { chargeOf($0) },
            eveningBefore: moreOften,
            journalNights: counted.counted)
    }

    /// Whether an answer came before the similar nights clearly more often than on usual evenings: at least half again
    /// as often and at least a quarter of the nights more.
    static func moreOftenThanUsual(count: Int, of nights: Int, usual: Int, of evenings: Int) -> Bool {
        guard nights > 0 else { return false }
        let share = Double(count) / Double(nights)
        let base = evenings > 0 ? Double(usual) / Double(evenings) : 0
        return share >= base * 1.5 && share - base >= 0.25
    }

    /// The same read straight from the store, for the night that ended on `day`.
    public static func nights(like day: String, reader: StoreReader, journalAliases: [String: String] = [:],
                              journalAliasOrder: [String: Int] = [:], calendar: Calendar = .current) async -> Finding? {
        guard let from = shift(day, by: -lookbackDays, calendar: calendar) else { return nil }
        let rows = StoreReader.mergeDaily(imported: await reader.unionDailyMetrics(from: from, to: day),
                                          computed: await reader.unionComputedDailyMetrics(from: from, to: day))
        let journal = await JournalRead.entries(reader: reader, from: from, to: day, aliases: journalAliases,
                                                aliasOrder: journalAliasOrder)
        return nights(like: day, rows: rows, journal: journal,
                      charge: await resolvedCharge(reader: reader, from: from, to: day, rows: rows), calendar: calendar)
    }

    /// Charge by day as the screens resolve it (`exploreSeries`, the layers over the daily column).
    static func resolvedCharge(reader: StoreReader, from: String, to: String, rows: [DailyMetric]) async -> [String: Double] {
        let series = await reader.exploreSeries(key: "recovery", source: "my-whoop", from: from, to: to,
                                                dailyRows: rows, suppressedSleepWakeDays: [])
        return Dictionary(series.map { ($0.day, $0.value) }, uniquingKeysWith: { _, last in last })
    }

    static func shift(_ day: String, by days: Int, calendar: Calendar) -> String? {
        let f = DayPicture.formatter(calendar)
        guard let date = f.date(from: day),
              let moved = DayPicture.gregorian(calendar).date(byAdding: .day, value: days, to: date) else {
            return nil
        }
        return f.string(from: moved)
    }
}
