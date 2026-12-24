import Foundation
import StrandAnalytics
import WhoopStore

// Moved from `Strand/Screens/StressView.swift` and `IntelligenceEngine` (Android plan B3 step 2). The app
// keeps the localised `explanation(band:…)` as an extension next to the Stress screen.

public enum StressMath {
    /// The first night each baseline still counts after a manual "Recalibrate baseline": HRV on its own
    /// epoch, resting HR on the recovery epoch, as Charge folds them. nil = every night counts.
    public struct Cut: Equatable, Sendable {
        public var hrvFirstNight: String?
        public var rhrFirstNight: String?

        public init(hrvFirstNight: String? = nil, rhrFirstNight: String? = nil) {
            self.hrvFirstNight = hrvFirstNight
            self.rhrFirstNight = rhrFirstNight
        }

        public static let none = Cut()

        /// The cut for the two recalibration epochs (epoch seconds, 0 when never recalibrated).
        public init(hrvBaselineEpoch: Double, recoveryBaselineEpoch: Double) {
            self.init(hrvFirstNight: Baselines.firstNightAfterRecalibration(epoch: hrvBaselineEpoch),
                      rhrFirstNight: Baselines.firstNightAfterRecalibration(epoch: recoveryBaselineEpoch))
        }

        public static func current(_ defaults: UserDefaults = .standard) -> Cut {
            Cut(hrvBaselineEpoch: Baselines.hrvBaselineEpoch(defaults),
                recoveryBaselineEpoch: Baselines.recoveryBaselineEpoch(defaults))
        }
    }

    public struct Reference: Equatable, Sendable {
        public let meanRHR: Double?
        public let sdRHR: Double
        public let meanHRV: Double?
        public let sdHRV: Double
        /// What the two-term z-sum is divided by when both terms count: the spread of a sum of two
        /// standard scores, `sqrt(2 + 2ρ)`, with ρ the correlation of resting HR and HRV-down over the
        /// same window (`pairCorrelation`). Resting HR and HRV move together (ρ about 0.65 on real
        /// data), so the plain sum counted one autonomic shift twice and swung the daily score across
        /// the whole 0–3 range within days. Dividing makes the sum a standard score again: same rank,
        /// calmer bands. 1 when it is not used.
        public let pairScale: Double

        public init(meanRHR: Double?, sdRHR: Double, meanHRV: Double?, sdHRV: Double, pairScale: Double = 1) {
            self.meanRHR = meanRHR; self.sdRHR = sdRHR
            self.meanHRV = meanHRV; self.sdHRV = sdHRV
            self.pairScale = pairScale
        }
    }

    /// Fewest window nights carrying BOTH resting HR and HRV before their correlation is estimated.
    /// Below it ρ is taken as 0 (independent terms, scale `sqrt 2`), never a population constant.
    public static let minPairNights = 7

    /// What `days[index]` is read against: up to the 30 rows before it, keeping only the nights after a
    /// recalibration. Shared by the live Stress screen and the stored series, so a chart and the screen
    /// cannot disagree. Before the cut, the window kept the nights before a reset, so a recalibrated
    /// HRV baseline of 78 ms still read a night of 82 ms as "HRV is down". A day before the reset keeps
    /// its own past: the cut applies only from the first night it counts.
    public static func reference(before index: Int, in days: [DailyMetric], cut: Cut) -> Reference {
        let window = index > 0 ? days[0..<index].suffix(30) : []
        let scored = index < days.count ? days[index].day : nil
        func counts(_ day: DailyMetric, from first: String?) -> Bool {
            guard let first, let scored, scored >= first else { return true }
            return day.day >= first
        }
        let rhrBase = window.filter { counts($0, from: cut.rhrFirstNight) }
            .compactMap { $0.restingHr }.map(Double.init)
        let hrvBase = window.filter { counts($0, from: cut.hrvFirstNight) }
            .compactMap { $0.avgHrv }
        let meanRHR = mean(rhrBase)
        let meanHRV = mean(hrvBase)
        let pairs = window.filter { counts($0, from: cut.rhrFirstNight) && counts($0, from: cut.hrvFirstNight) }
            .compactMap { d -> (Double, Double)? in
                guard let r = d.restingHr, let h = d.avgHrv else { return nil }
                return (Double(r), -h)
            }
        return Reference(meanRHR: meanRHR, sdRHR: std(rhrBase, mean: meanRHR),
                         meanHRV: meanHRV, sdHRV: std(hrvBase, mean: meanHRV),
                         pairScale: (2 + 2 * pairCorrelation(pairs)).squareRoot())
    }

    /// Pearson correlation of resting HR and HRV-down over the window's paired nights, clamped to
    /// 0…1 (a negative estimate would make the sum's spread smaller than either term's, which no
    /// physiology supports and which would amplify rather than calm the score). 0 below
    /// `minPairNights` or without spread.
    static func pairCorrelation(_ pairs: [(Double, Double)]) -> Double {
        guard pairs.count >= minPairNights else { return 0 }
        let n = Double(pairs.count)
        let mx = pairs.reduce(0) { $0 + $1.0 } / n
        let my = pairs.reduce(0) { $0 + $1.1 } / n
        var sxy = 0.0, sxx = 0.0, syy = 0.0
        for (x, y) in pairs {
            sxy += (x - mx) * (y - my); sxx += (x - mx) * (x - mx); syy += (y - my) * (y - my)
        }
        guard sxx > 1e-12, syy > 1e-12 else { return 0 }
        return min(max(sxy / (sxx * syy).squareRoot(), 0), 1)
    }

    /// The daily 0–3 stress of one day read against `reference`: the z-sum of resting HR up and HRV
    /// down, divided by `pairScale` when both terms count, squashed. nil when neither signal has a
    /// reference (no fabricated neutral value). The ONE daily formula: the stored series
    /// (`proxyRows`) and the Stress screen's live fallback both read it.
    public static func level(rhrToday: Double?, hrvToday: Double?, reference r: Reference) -> Double? {
        guard (rhrToday != nil && r.meanRHR != nil) || (hrvToday != nil && r.meanHRV != nil) else { return nil }
        let raw = rawScore(rhrToday: rhrToday, meanRHR: r.meanRHR, sdRHR: r.sdRHR,
                           hrvToday: hrvToday, meanHRV: r.meanHRV, sdHRV: r.sdHRV)
        let bothTerms = rhrToday != nil && r.meanRHR != nil && r.sdRHR > 0.0001
            && hrvToday != nil && r.meanHRV != nil && r.sdHRV > 0.0001
        return squash(bothTerms ? raw / r.pairScale : raw)
    }

    /// The Stress screen's reading: the newest day that carries a signal, scored, with its deltas against its
    /// window and the daily trend beside it.
    public struct Daily: Equatable, Sendable {
        public struct Point: Equatable, Sendable {
            public let day: String
            public let value: Double
        }
        /// The day scored: the newest one with resting HR, HRV or a stored value (#543 carry).
        public let day: String
        /// 0–3: the stored value when the day has one, else `level` against the day's window.
        public let score: Double
        public let usingStored: Bool
        public let rhrToday: Int?
        public let hrvToday: Double?
        /// The scored day minus its window's mean, nil without both.
        public let rhrDelta: Double?
        public let hrvDelta: Double?
        /// Every day oldest first: its stored value, else `level` against the scored day's window, so the line
        /// is comparable. Days that cannot be read are left out.
        public let trend: [Point]
    }

    /// What the Stress screen shows (`StressModel` on both phones): stored rows clamped to 0–3 win, every other
    /// day reads the one daily formula (`level`) against the scored day's window after the recalibration cut.
    /// `days` oldest first. nil when there is no usable signal at all.
    public static func daily(days: [DailyMetric], stored: [String: Double], cut: Cut) -> Daily? {
        let storedByDay = stored.mapValues { min(max($0, 0), 3) }
        guard let idx = days.lastIndex(where: {
            $0.restingHr != nil || $0.avgHrv != nil || storedByDay[$0.day] != nil
        }) ?? days.indices.last else { return nil }
        let today = days[idx]
        let reference = reference(before: idx, in: days, cut: cut)
        let rhrT = today.restingHr.map(Double.init)
        let hrvT = today.avgHrv
        let storedToday = storedByDay[today.day]
        let derived = level(rhrToday: rhrT, hrvToday: hrvT, reference: reference)
        guard let score = storedToday ?? derived else { return nil }
        let trend = days.compactMap { d -> Daily.Point? in
            if let v = storedByDay[d.day] { return Daily.Point(day: d.day, value: v) }
            return level(rhrToday: d.restingHr.map(Double.init), hrvToday: d.avgHrv, reference: reference)
                .map { Daily.Point(day: d.day, value: $0) }
        }
        return Daily(day: today.day, score: score, usingStored: storedToday != nil, rhrToday: today.restingHr,
                     hrvToday: hrvT,
                     rhrDelta: rhrT.flatMap { r in reference.meanRHR.map { r - $0 } },
                     hrvDelta: hrvT.flatMap { h in reference.meanHRV.map { h - $0 } },
                     trend: trend)
    }

    public static func mean(_ xs: [Double]) -> Double? {
        guard !xs.isEmpty else { return nil }
        return xs.reduce(0, +) / Double(xs.count)
    }

    /// Population standard deviation; 0 when there's no spread.
    public static func std(_ xs: [Double], mean m: Double?) -> Double {
        guard let m, xs.count > 1 else { return 0 }
        let v = xs.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(xs.count)
        return v.squareRoot()
    }

    /// Combined autonomic z-score. RHR-up and HRV-down both push it positive.
    public static func rawScore(
        rhrToday: Double?, meanRHR: Double?, sdRHR: Double,
        hrvToday: Double?, meanHRV: Double?, sdHRV: Double
    ) -> Double {
        var sum = 0.0
        if let r = rhrToday, let m = meanRHR, sdRHR > 0.0001 {
            sum += (r - m) / sdRHR            // up = stress
        }
        if let h = hrvToday, let m = meanHRV, sdHRV > 0.0001 {
            sum += (m - h) / sdHRV            // down = stress
        }
        return sum
    }

    /// Logistic squash of the raw z-sum onto 0–3 (baseline 0 → 1.5).
    public static func squash(_ raw: Double) -> Double {
        let s = 3.0 / (1.0 + exp(-raw))
        return min(max(s, 0), 3)
    }

    /// Daily 0–3 stress-proxy points (#R-stress-chart) — the SAME z-score formula `StressView` derives
    /// live when nothing is stored for a day (`rawScore`/`squash` over a rolling RHR/HRV
    /// baseline), computed here so it can be PERSISTED and therefore charted (`plot_metric`'s generic
    /// day-series lookup only finds keys that are actually in the store — "stress" never was). `days` must
    /// be oldest→newest; the baseline for each day is up to the 30 days ending the day BEFORE it, the exact
    /// window `StressModel.init` uses, so a plotted chart and the live Stress screen never disagree. A day
    /// with neither a resting HR nor an HRV reading (and no baseline to fall back on either) is skipped —
    /// no fabricated value.
    public static func proxyRows(days: [DailyMetric], cut: Cut) -> [MetricPoint] {
        var rows: [MetricPoint] = []
        for (idx, today) in days.enumerated() {
            let reference = reference(before: idx, in: days, cut: cut)
            guard let value = level(rhrToday: today.restingHr.map(Double.init), hrvToday: today.avgHrv,
                                    reference: reference) else { continue }
            rows.append(MetricPoint(day: today.day, key: "stress", value: value))
        }
        return rows
    }

    /// Every one of NOOP's own stress rows over `days`, read again: the analysis rebuild (AI-31 and later).
    ///
    /// `days` is the whole merged daily history, oldest first, so each day reads its full 30-row reference.
    /// Days in `importedDays` carry a stress value from a WHOOP export and are left as they are. Every other
    /// day takes the current reading when it differs from `existing`, or loses its row when the current rule
    /// cannot score it.
    public static func proxyRebuild(days: [DailyMetric], cut: Cut,
                                    existing: [String: Double], importedDays: Set<String>)
        -> (upserts: [MetricPoint], deletions: [String]) {
        let fresh = Dictionary(proxyRows(days: days, cut: cut).map { ($0.day, $0) },
                               uniquingKeysWith: { _, b in b })
        var upserts: [MetricPoint] = []
        var deletions: [String] = []
        for day in days.map(\.day) where !importedDays.contains(day) {
            let stored = existing[day]
            if let row = fresh[day] {
                if stored.map({ abs($0 - row.value) > 1e-9 }) ?? true { upserts.append(row) }
            } else if stored != nil {
                deletions.append(day)
            }
        }
        return (upserts, deletions)
    }

    /// The stored stress rows a recalibration made stale, and what replaces them.
    ///
    /// `proxyRows` reads each day against the nights after a manual "Recalibrate baseline", but a
    /// row is gap-filled and never overwritten, so a day written before the cut (or before this rule)
    /// kept its old reading. The days whose 30-row window reaches back across the first counted night
    /// are recomputed: from that night up to 30 rows past the later of the two cuts. Rows outside that
    /// interval read the same either way and stay untouched.
    ///
    /// Only NOOP's own proxy rows change. An imported WHOOP export writes a stress value together with
    /// its daily row under the same source, so every day in `importedDays` is left as it is. A day the
    /// new rule cannot score (no counted night before it yet) loses its stale row instead of keeping it.
    /// `days` must start on or before the first counted night, or the window would miss counted nights;
    /// otherwise nothing is repaired.
    public static func proxyRepairs(days: [DailyMetric], cut: Cut,
                                    existing: [String: Double], importedDays: Set<String>)
        -> (upserts: [MetricPoint], deletions: [String]) {
        let cuts = [cut.hrvFirstNight, cut.rhrFirstNight].compactMap { $0 }
        guard let earliest = cuts.min(), let latest = cuts.max(),
              let firstDay = days.first?.day, firstDay <= earliest,
              let start = days.firstIndex(where: { $0.day >= earliest }) else { return ([], []) }
        let lastCut = days.firstIndex(where: { $0.day >= latest }) ?? days.count
        let end = min(days.count, lastCut + 30)
        guard start < end else { return ([], []) }
        let fresh = Dictionary(proxyRows(days: days, cut: cut).map { ($0.day, $0) },
                               uniquingKeysWith: { _, b in b })
        var upserts: [MetricPoint] = []
        var deletions: [String] = []
        for day in days[start..<end].map(\.day) where !importedDays.contains(day) {
            let stored = existing[day]
            if let row = fresh[day] {
                if stored.map({ abs($0 - row.value) > 1e-9 }) ?? true { upserts.append(row) }
            } else if stored != nil {
                deletions.append(day)
            }
        }
        return (upserts, deletions)
    }
}
