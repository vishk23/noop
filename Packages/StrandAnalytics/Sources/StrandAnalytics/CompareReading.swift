import Foundation

// CompareReading.swift — how the Compare screen reads two or more daily series.
//
// Pure, deterministic, database-free, so the Android shell can reach the same answers through the core.
// Three questions live here rather than in a view:
//   1. where a drawn line must break, because the days between two readings hold no data;
//   2. which days two series share, optionally with the second series read one or two days later;
//   3. whether a pairing is strong enough to draw a fit line through, decided by the app's one
//      significance rule (`SignificanceRule`) over every pair the screen shows at once.
// The statistic itself is `CorrelationEngine.pearson`; nothing new is computed here.

public enum CompareReading {

    // MARK: - Line breaks

    /// The largest step, in calendar days, a line may bridge. Two days means one missing day is still
    /// joined (a night without the strap should not cut a month into pieces), while three or more days
    /// without a reading leave a visible gap instead of a straight line that reads as data.
    public static let maxGapDays = 2

    /// The run each row belongs to, in input order. Rows are expected oldest first. A row starts a new
    /// run when its day lies more than `maxGapDays` after the previous row's day, when the days run
    /// backwards, or when either day cannot be read as "yyyy-MM-dd". Runs are numbered from 0.
    public static func runs(days: [String], maxGapDays: Int = maxGapDays) -> [Int] {
        var out: [Int] = []
        out.reserveCapacity(days.count)
        var run = 0
        var previous: Int?
        for day in days {
            let current = ActivityHeatmap.epochDay(day)
            if let p = previous, let c = current {
                let step = c - p
                if step < 0 || step > maxGapDays { run += 1 }
            } else if !out.isEmpty {
                run += 1
            }
            out.append(run)
            previous = current
        }
        return out
    }

    // MARK: - Pairing

    /// How many days later the second series is read. Same day, one day later or two days later, so a
    /// delayed relation (a hard day and the next morning's Charge) can be looked at without implying cause.
    public enum Shift: Int, CaseIterable, Sendable, Identifiable {
        case sameDay = 0
        case oneDay = 1
        case twoDays = 2
        public var id: Int { rawValue }
    }

    /// One shared day: the first series on `day`, the second on `day` plus the shift.
    public struct PairedDay: Equatable, Sendable {
        public let day: String
        public let a: Double
        public let b: Double
        public init(day: String, a: Double, b: Double) {
            self.day = day; self.a = a; self.b = b
        }
    }

    /// The days on which both series hold a value, the second read `shiftDays` later, oldest first. A
    /// repeated day keeps its last value (the same last-write rule as `CorrelationEngine.alignByDay`).
    /// With `shiftDays` 0 the values equal `CorrelationEngine.alignByDay(a, b)`.
    public static func paired(_ a: [(day: String, value: Double)],
                              _ b: [(day: String, value: Double)],
                              shiftDays: Int = 0) -> [PairedDay] {
        var mapA: [String: Double] = [:]
        for row in a { mapA[row.day] = row.value }
        var mapB: [String: Double] = [:]
        for row in b { mapB[row.day] = row.value }
        var out: [PairedDay] = []
        for day in mapA.keys.sorted() {
            guard let later = CorrelationEngine.shiftDay(day, by: shiftDays), let bv = mapB[later],
                  let av = mapA[day] else { continue }
            out.append(PairedDay(day: day, a: av, b: bv))
        }
        return out
    }

    /// How many calendar days hold a value in every one of `series`. Zero for fewer than two series.
    public static func sharedDayCount(_ series: [[String]]) -> Int {
        guard series.count >= 2 else { return 0 }
        var shared = Set(series[0])
        for days in series.dropFirst() { shared.formIntersection(days) }
        return shared.count
    }

    // MARK: - Strong or weak

    /// What a pairing supports.
    public enum Verdict: String, Equatable, Sendable {
        /// Enough shared days and the relation survives the significance rule: a fit line may be drawn.
        case clear
        /// Enough shared days, but no relation that survives the rule: no line.
        case unclear
        /// Fewer shared days than the rule needs (or one series never varies): no line.
        case tooFew
    }

    /// One pairing as the screen presents it.
    public struct PairReading: Equatable, Sendable {
        public let n: Int
        public let correlation: Correlation?
        public let verdict: Verdict
        /// A fit line is drawn only through a clear relation.
        public var showsFitLine: Bool { verdict == .clear }
        public init(n: Int, correlation: Correlation?, verdict: Verdict) {
            self.n = n; self.correlation = correlation; self.verdict = verdict
        }
    }

    /// Reads every pairing one screen shows at once as one family: Pearson per pairing, then the
    /// app's significance rule over the family (`SignificanceRule.clear`, Benjamini–Hochberg at its
    /// q). A pairing with fewer than `SignificanceRule.minimumPairs` days, or with a series that never
    /// varies, is `tooFew` and does not enlarge the family. Output follows input order.
    public static func read(family: [[PairedDay]]) -> [PairReading] {
        let correlations = family.map { days in CorrelationEngine.pearson(days.map { ($0.a, $0.b) }) }
        let clear = SignificanceRule.clear(
            pValues: correlations.map { $0?.pApprox ?? 1 },
            pairs: zip(family, correlations).map { days, c in c == nil ? 0 : days.count })
        return family.indices.map { i in
            let n = family[i].count
            guard let c = correlations[i], n >= SignificanceRule.minimumPairs else {
                return PairReading(n: n, correlation: correlations[i], verdict: .tooFew)
            }
            return PairReading(n: n, correlation: c, verdict: clear[i] ? .clear : .unclear)
        }
    }
}
