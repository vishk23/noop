import Foundation
import WhoopStore

// JournalEffectEngine.swift — what each journal behaviour does to each outcome (journal plan 2026-12-07, section E).
//
// One run compares, per behaviour and outcome:
// - occurrence: days with against days without, at the lags that fit the outcome (the next and the following morning
//   for the body's measures, the same and the next day for the wearer's own feelings), the better lag kept;
// - amount: the change per unit (per drink, per 100 mg), from yes-days with an amount and no-days at zero, pulled
//   towards a population prior while the wearer's days are few;
// - timing: late against early yes-days, by the hours from the last time to sleep onset.
//
// Every comparison is adjusted for the day's other circumstances with a small least-squares fit (the strain of the
// day before the outcome, the night's sleep when the outcome is not itself a sleep measure, an outcome that falls on a
// Saturday or Sunday, so a Friday or Saturday evening before a free morning).
// p-values come from Student's t (`StudentT`), and the better of an outcome's two lags pays for the choice (Šidák), so
// with no link a pair comes out below p 0.1 on one run in ten, as the threshold says, not on one in five.
// Sick and travel days, and the day after a sick day, leave every comparison but their own. Every test of a run
// is one family for the Benjamini–Hochberg correction. Nothing here claims a cause: the rows say what went together.
//
// Stages: collecting below `tendencyPairs` days on the smaller side, a tendency from there, clear from `clearPairs`
// once the corrected p-value passes `SignificanceRule.fdrQ`. A tendency is shown only when its corrected p-value
// passes the looser `tendencyQ` (owner, 2026-12-07): an uncorrected p below 0.1 had shown 37 of 400 pairs with no
// link at all.
//
// Analysis migration required: yes. A new derived table; AI-40's rebuild fills it (`RebuildStep.journalEffects`).

public enum JournalEffectEngine {

    public static let tendencyPairs = 5
    public static let clearPairs = 10
    /// The false-discovery rate a shown tendency is corrected at: looser than "clear", still a family's correction.
    public static let tendencyQ = 0.25
    /// Yes-days with an amount needed for a per-unit estimate.
    public static let amountDays = 8
    /// Days of the wearer's that weigh as much as the prior in the per-unit estimate.
    public static let priorWeightDays = 10.0

    /// The outcomes the body measures each morning, with the lags tested.
    public static let bodyOutcomes = ["recovery", "hrv", "rhr", "sleep_performance", "deep_share"]
    public static let sleepOutcomes: Set<String> = ["sleep_performance", "deep_share"]
    /// The wearer's own feelings as outcomes.
    /// The day check's scales, then the felt scales the wearer may add (felt sleep quality, muscle soreness,
    /// tiredness): read as outcomes, never as a cause of another feeling.
    public static let feelingOutcomes = ["mood", "energy", "tension", "sleep_quality_felt", "muscle_soreness", "tiredness"]

    public static func lags(for outcome: String) -> [Int] { feelingOutcomes.contains(outcome) ? [0, 1] : [1, 2] }

    /// Felt scales that describe the night after the journal day, the night the strap measured for the next morning:
    /// outcomes only, never a cause ("How well I slept" before a high Charge says the same night twice).
    public static let nightScales: Set<String> = ["sleep_quality_felt"]

    static func isNightScale(_ key: String) -> Bool {
        nightScales.contains(key.split(separator: ".", maxSplits: 1).first.map(String.init) ?? key)
    }

    /// Everything one run needs, keyed by journal day ("yyyy-MM-dd").
    public struct Input: Sendable {
        /// Behaviour key → day → yes or no. Only answered days.
        public var answers: [String: [String: Bool]] = [:]
        /// Behaviour key → yes-day → amount.
        public var amounts: [String: [String: Double]] = [:]
        /// Behaviour key → yes-day → hours from the last time to the night's sleep onset.
        public var hoursBeforeSleep: [String: [String: Double]] = [:]
        /// Behaviour key → days whose answer was carried over from the day before.
        public var carried: [String: Set<String>] = [:]
        /// Outcome → day → value.
        public var outcomes: [String: [String: Double]] = [:]
        /// Day → that day's strain (Effort).
        public var strainByDay: [String: Double] = [:]
        /// Day → the sleep (minutes) of the night that ended that morning.
        public var sleepMinutesByDay: [String: Double] = [:]
        /// Days left out of every comparison except those of `exclusionKeys` (sick and travel days).
        public var excludedDays: Set<String> = []
        public var exclusionKeys: Set<String> = []
        /// Behaviour key → per-unit prior for an outcome (alcohol per drink), else zero.
        public var priors: [String: [String: Double]] = [:]
        /// Behaviour key → hours before sleep that count as late.
        public var lateHours: [String: Double] = [:]
        /// Keys that are feeling ends ("mood.low"): never compared against a feeling outcome.
        public var feelingKeys: Set<String> = []

        public init() {}
    }

    /// One window's rows. `from` limits the days (nil: all of them); `today` stamps the rows and anchors the 30-day
    /// check.
    public static func rows(_ input: Input, window: String, from: String?, today: String) -> [BehaviourEffectRow] {
        var tests: [(row: BehaviourEffectRow, p: Double?)] = []
        let inWindow: (String) -> Bool = { d in (from.map { d >= $0 } ?? true) && d <= today }

        for key in input.answers.keys.sorted() where !isNightScale(key) {
            let answers = input.answers[key]!.filter { inWindow($0.key) }
            let excluded = input.exclusionKeys.contains(key) ? Set<String>() : input.excludedDays
            let yes = Set(answers.filter { $0.value && !excluded.contains($0.key) }.map(\.key))
            let no = Set(answers.filter { !$0.value && !excluded.contains($0.key) }.map(\.key))
            let hints = Hints(key: key, answers: answers, yes: yes, carried: input.carried[key] ?? [], today: today)

            for outcome in bodyOutcomes + feelingOutcomes {
                if feelingOutcomes.contains(outcome) && (input.feelingKeys.contains(key) || feelingOutcomes.contains(key)) { continue }
                guard let series = input.outcomes[outcome], !series.isEmpty else { continue }
                if let test = occurrence(key: key, outcome: outcome, yes: yes, no: no, series: series, input: input,
                                         window: window, today: today, hints: hints) {
                    tests.append(test)
                }
                if let test = amount(key: key, outcome: outcome, yes: yes, no: no, series: series, input: input,
                                     window: window, today: today) {
                    tests.append(test)
                }
                if let test = timing(key: key, outcome: outcome, yes: yes, series: series, input: input,
                                     window: window, today: today) {
                    tests.append(test)
                }
            }
        }

        // One family for the whole run.
        let indexed = tests.enumerated().filter { $0.element.p != nil }
        let adjusted = SignificanceRule.adjusted(indexed.map { $0.element.p! })
        var out = tests.map(\.row)
        for (n, item) in indexed.enumerated() {
            out[item.offset].q = adjusted[n]
        }
        for i in out.indices { finishStage(&out[i]) }
        return out
    }

    // MARK: - Hints

    struct Hints {
        var weekdayShare: Double?
        var carriedShare: Double?
        var unchanged30: Bool

        init(key: String, answers: [String: Bool], yes: Set<String>, carried: Set<String>, today: String) {
            if yes.count >= 7 {
                var counts: [Int: Int] = [:]
                for d in yes { if let w = JournalEffectEngine.weekday(d) { counts[w, default: 0] += 1 } }
                let top = counts.values.sorted(by: >).prefix(2).reduce(0, +)
                weekdayShare = Double(top) / Double(yes.count)
            }
            if !answers.isEmpty {
                carriedShare = Double(answers.keys.filter { carried.contains($0) }.count) / Double(answers.count)
            }
            let last30 = answers.keys.sorted().suffix(30).compactMap { answers[$0] }
            unchanged30 = last30.count >= 30 && Set(last30).count == 1
        }
    }

    // MARK: - Occurrence

    static func occurrence(key: String, outcome: String, yes: Set<String>, no: Set<String>, series: [String: Double],
                           input: Input, window: String, today: String, hints: Hints)
        -> (row: BehaviourEffectRow, p: Double?)? {
        var best: (lag: Int, effect: BehaviorEffect)?
        var compared = 0
        for lag in lags(for: outcome) {
            let shifted = shifted(series, lag)
            guard let e = BehaviorInsights.effect(behaviorDays: yes, controlDays: no, outcomeByDay: shifted,
                                                  behavior: key, outcome: outcome) else { continue }
            compared += 1
            if best == nil || e.pApprox < best!.effect.pApprox { best = (lag, e) }
        }
        let primaryLag = lags(for: outcome)[0]
        var row = BehaviourEffectRow(behaviourId: key, outcome: outcome, kind: "occurrence", window: window,
                                     lag: best?.lag ?? primaryLag, nWith: best?.effect.nWith ?? 0,
                                     nWithout: best?.effect.nWithout ?? 0, stage: "collecting",
                                     weekdayShare: hints.weekdayShare, carriedShare: hints.carriedShare,
                                     unchanged30: hints.unchanged30, computedDay: today)
        guard let best else {
            // Nothing to compare yet: still a row, so the journal can say how many days are missing.
            let shifted = shifted(series, primaryLag)
            row.nWith = yes.filter { shifted[$0] != nil }.count
            row.nWithout = no.filter { shifted[$0] != nil }.count
            return yes.isEmpty && no.isEmpty ? nil : (row, nil)
        }
        let e = best.effect
        row.meanWith = e.meanWith
        row.meanWithout = e.meanWithout
        row.delta = e.delta
        row.cohensD = e.cohensD
        // The better of the compared lags was chosen after looking: its p pays for that choice.
        let p = 1 - pow(1 - e.pApprox, Double(max(1, compared)))
        row.p = p
        row.adjustedDelta = adjusted(indicatorDays: yes, controlDays: no, lag: best.lag, outcome: outcome,
                                     series: series, input: input)
        return (row, p)
    }

    // MARK: - Amount

    static func amount(key: String, outcome: String, yes: Set<String>, no: Set<String>, series: [String: Double],
                       input: Input, window: String, today: String) -> (row: BehaviourEffectRow, p: Double?)? {
        guard let amounts = input.amounts[key] else { return nil }
        let lag = lags(for: outcome)[0]
        let shifted = shifted(series, lag)
        var xs: [Double] = [], ys: [Double] = [], days: [String] = []
        for d in yes.sorted() { if let a = amounts[d], let y = shifted[d] { xs.append(a); ys.append(y); days.append(d) } }
        let withAmount = xs.count
        guard withAmount >= amountDays else { return nil }
        for d in no.sorted() { if let y = shifted[d] { xs.append(0); ys.append(y); days.append(d) } }
        guard Set(xs).count >= 3 else { return nil }
        guard let fit = fitWithCovariates(primary: xs, outcome: ys, days: days, lag: lag, outcomeKey: outcome, input: input)
        else { return nil }
        let prior = input.priors[key]?[outcome] ?? 0
        let weight = Double(withAmount) / (Double(withAmount) + priorWeightDays)
        let shrunk = weight * fit.slope + (1 - weight) * prior
        let row = BehaviourEffectRow(behaviourId: key, outcome: outcome, kind: "amount", window: window, lag: lag,
                                     nWith: withAmount, nWithout: xs.count - withAmount, delta: fit.slope,
                                     adjustedDelta: shrunk, p: fit.p, stage: "collecting", computedDay: today)
        return (row, fit.p)
    }

    // MARK: - Timing

    static func timing(key: String, outcome: String, yes: Set<String>, series: [String: Double], input: Input,
                       window: String, today: String) -> (row: BehaviourEffectRow, p: Double?)? {
        guard let hours = input.hoursBeforeSleep[key], let edge = input.lateHours[key] else { return nil }
        let late = Set(yes.filter { (hours[$0] ?? .infinity) <= edge })
        let early = Set(yes.filter { hours[$0].map { $0 > edge } ?? false })
        guard late.count >= 3, early.count >= 3 else { return nil }
        let lag = lags(for: outcome)[0]
        let shifted = shifted(series, lag)
        guard let e = BehaviorInsights.effect(behaviorDays: late, controlDays: early, outcomeByDay: shifted,
                                              behavior: key, outcome: outcome) else { return nil }
        let row = BehaviourEffectRow(behaviourId: key, outcome: outcome, kind: "timing", window: window, lag: lag,
                                     nWith: e.nWith, nWithout: e.nWithout, meanWith: e.meanWith,
                                     meanWithout: e.meanWithout, delta: e.delta,
                                     adjustedDelta: adjusted(indicatorDays: late, controlDays: early, lag: lag,
                                                             outcome: outcome, series: series, input: input),
                                     cohensD: e.cohensD, p: e.pApprox, stage: "collecting", computedDay: today)
        return (row, e.pApprox)
    }

    // MARK: - Stage

    static func finishStage(_ row: inout BehaviourEffectRow) {
        let smaller = min(row.nWith, row.nWithout)
        row.needsSide = row.nWith <= row.nWithout ? "with" : "without"
        if smaller < tendencyPairs || row.p == nil {
            row.stage = "collecting"
            row.daysToNextStage = max(1, tendencyPairs - smaller)
            row.shown = false
            return
        }
        if smaller >= clearPairs, let q = row.q, q <= SignificanceRule.fdrQ {
            row.stage = "clear"
            row.daysToNextStage = nil
            row.needsSide = nil
            row.shown = true
            return
        }
        row.stage = "tendency"
        row.daysToNextStage = smaller < clearPairs ? clearPairs - smaller : nil
        row.shown = (row.q ?? 1) <= tendencyQ
    }

    // MARK: - Adjustment

    /// The with-minus-without difference after the day's circumstances, or nil when too few complete days remain.
    static func adjusted(indicatorDays: Set<String>, controlDays: Set<String>, lag: Int, outcome: String,
                         series: [String: Double], input: Input) -> Double? {
        let shifted = shifted(series, lag)
        var xs: [Double] = [], ys: [Double] = [], days: [String] = []
        for d in indicatorDays.union(controlDays).sorted() {
            guard let y = shifted[d] else { continue }
            xs.append(indicatorDays.contains(d) ? 1 : 0); ys.append(y); days.append(d)
        }
        guard xs.filter({ $0 == 1 }).count >= 3, xs.filter({ $0 == 0 }).count >= 3 else { return nil }
        return fitWithCovariates(primary: xs, outcome: ys, days: days, lag: lag, outcomeKey: outcome, input: input)?.slope
    }

    struct Fit { let slope: Double; let p: Double? }

    /// Least squares of the outcome on the primary variable plus the circumstances present on at least 80 % of the
    /// days; days missing a kept circumstance drop out. Nil below twice the column count plus six days.
    static func fitWithCovariates(primary: [Double], outcome: [Double], days: [String], lag: Int, outcomeKey: String,
                                  input: Input) -> Fit? {
        let outcomeDays = days.map { add($0, lag) }
        let strain = outcomeDays.map { input.strainByDay[add($0, -1)] }
        let sleep = sleepOutcomes.contains(outcomeKey) ? nil : outcomeDays.map { input.sleepMinutesByDay[$0] }
        // A free morning: the outcome falls on a Saturday or Sunday (after a Friday or Saturday evening).
        let weekend = outcomeDays.map { d -> Double? in weekday(d).map { $0 == 6 || $0 == 7 ? 1 : 0 } }
        var columns: [[Double?]] = []
        for candidate in [strain, sleep, weekend].compactMap({ $0 }) {
            let present = candidate.compactMap { $0 }
            if Double(present.count) >= 0.8 * Double(candidate.count), Set(present).count > 1 { columns.append(candidate) }
        }
        var rows: [[Double]] = [], ys: [Double] = []
        for i in primary.indices {
            let extra = columns.map { $0[i] }
            guard !extra.contains(where: { $0 == nil }) else { continue }
            rows.append([1, primary[i]] + extra.map { $0! })
            ys.append(outcome[i])
        }
        let k = 2 + columns.count
        guard rows.count >= 2 * k + 6 else { return nil }
        guard let (beta, se) = leastSquares(rows, ys) else { return nil }
        let p: Double? = se[1] > 0 ? StudentT.twoSidedP(t: beta[1] / se[1], df: Double(rows.count - k)) : nil
        return Fit(slope: beta[1], p: p)
    }

    /// Ordinary least squares by the normal equations; coefficients and their standard errors.
    static func leastSquares(_ x: [[Double]], _ y: [Double]) -> ([Double], [Double])? {
        let n = x.count, k = x[0].count
        var xtx = Array(repeating: Array(repeating: 0.0, count: k), count: k)
        var xty = Array(repeating: 0.0, count: k)
        for r in 0..<n {
            for i in 0..<k {
                xty[i] += x[r][i] * y[r]
                for j in 0..<k { xtx[i][j] += x[r][i] * x[r][j] }
            }
        }
        guard let inverse = invert(xtx) else { return nil }
        let beta = (0..<k).map { i in (0..<k).reduce(0.0) { $0 + inverse[i][$1] * xty[$1] } }
        var rss = 0.0
        for r in 0..<n {
            let fitted = (0..<k).reduce(0.0) { $0 + x[r][$1] * beta[$1] }
            rss += (y[r] - fitted) * (y[r] - fitted)
        }
        let sigma2 = rss / Double(max(1, n - k))
        let se = (0..<k).map { sqrt(max(0, sigma2 * inverse[$0][$0])) }
        return (beta, se)
    }

    /// Gauss–Jordan inverse with partial pivoting; nil for a singular matrix.
    static func invert(_ m: [[Double]]) -> [[Double]]? {
        let k = m.count
        var a = m
        var inv = (0..<k).map { i in (0..<k).map { $0 == i ? 1.0 : 0.0 } }
        for col in 0..<k {
            guard let pivot = (col..<k).max(by: { abs(a[$0][col]) < abs(a[$1][col]) }), abs(a[pivot][col]) > 1e-9 else {
                return nil
            }
            a.swapAt(col, pivot); inv.swapAt(col, pivot)
            let scale = a[col][col]
            for j in 0..<k { a[col][j] /= scale; inv[col][j] /= scale }
            for r in 0..<k where r != col {
                let f = a[r][col]
                guard f != 0 else { continue }
                for j in 0..<k { a[r][j] -= f * a[col][j]; inv[r][j] -= f * inv[col][j] }
            }
        }
        return inv
    }

    // MARK: - Days

    static func add(_ day: String, _ n: Int) -> String {
        n == 0 ? day : DayNumber.of(day).map { DayNumber.key($0 + n) } ?? day
    }

    /// ISO weekday, Monday 1 to Sunday 7.
    static func weekday(_ day: String) -> Int? {
        DayNumber.of(day).map { (($0 % 7) + 10) % 7 + 1 }   // day 0, 1970-01-01, was a Thursday
    }

    /// The outcome on day D, keyed by the journal day D − lag it follows.
    static func shifted(_ series: [String: Double], _ lag: Int) -> [String: Double] {
        if lag == 0 { return series }
        var out = [String: Double](minimumCapacity: series.count)
        for (day, value) in series { if let n = DayNumber.of(day) { out[DayNumber.key(n - lag)] = value } }
        return out
    }
}

/// "yyyy-MM-dd" keys as day numbers (days since 1970-01-01, proleptic Gregorian) and back, without a calendar object:
/// one run shifts days and reads weekdays some hundred thousand times, and building a calendar for each made a
/// journal of forty entries take most of a minute.
enum DayNumber {
    static func of(_ day: String) -> Int? {
        let u = Array(day.utf8)
        guard u.count == 10, u[4] == 45, u[7] == 45 else { return nil }
        func number(_ range: Range<Int>) -> Int? {
            var value = 0
            for i in range {
                let digit = Int(u[i]) - 48
                guard (0...9).contains(digit) else { return nil }
                value = value * 10 + digit
            }
            return value
        }
        guard let y = number(0..<4), let m = number(5..<7), let d = number(8..<10),
              (1...12).contains(m), d >= 1 else { return nil }
        // Hinnant's days-from-civil.
        let year = m <= 2 ? y - 1 : y
        let era = (year >= 0 ? year : year - 399) / 400
        let yearOfEra = year - era * 400
        let dayOfYear = (153 * ((m + 9) % 12) + 2) / 5 + d - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    static func key(_ number: Int) -> String {
        let z = number + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let mp = (5 * dayOfYear + 2) / 153
        let d = dayOfYear - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yearOfEra + era * 400 + (m <= 2 ? 1 : 0)
        func pad(_ v: Int, _ width: Int) -> String {
            let s = String(v)
            return String(repeating: "0", count: max(0, width - s.count)) + s
        }
        return pad(y, 4) + "-" + pad(m, 2) + "-" + pad(d, 2)
    }
}
