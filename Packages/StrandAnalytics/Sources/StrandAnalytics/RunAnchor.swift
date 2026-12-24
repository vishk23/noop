import Foundation

// RunAnchor.swift — the running planner's anchor, its race predictions and its pace zones (Training Load plan
// §9.3 Paket 3, Q35, Q36, Q40; release B).
//
// The anchor is the wearer's own performance, in this order (Q35):
//   1. a race or a test of the last 8 weeks,
//   2. otherwise the best sustained effort a GPS run recorded in that time,
//   3. otherwise the measured VO₂max (`MeasuredVO2`, never NOOP's own estimate).
// Without any of them the planner runs by heart rate and feel only, and nothing is predicted (Q40).
//
// Methods, checked against their sources on 2026-11-30:
//   - Daniels and Gilbert (1979, "Oxygen Power"): the oxygen cost of running at v metres per minute,
//     VO₂ = −4.60 + 0.182258·v + 0.000104·v², and the share of VO₂max sustainable for t minutes,
//     0.8 + 0.1894393·e^(−0.012778·t) + 0.2989558·e^(−0.1932605·t). A performance's VDOT is VO₂ ÷ share; an
//     equivalent performance at another distance is the time whose VDOT is the same.
//   - Riegel (1981, "Athletic Records and Human Endurance", American Scientist): T₂ = T₁·(D₂/D₁)^1.06, stated for
//     efforts between 3.5 and 230 minutes.
// The prediction's range spans both models (NOOP's own choice: two published models that disagree say more about
// the uncertainty than either alone), padded where they agree closely. An anchor is never used outside Riegel's
// 3.5 to 230 minutes. The marathon carries a note: both models assume the long runs to hold the pace, which
// recreational runners often lack; no correction factor is applied without a source checked for it.
// After 6 weeks without a hard effort the anchor is marked aged: predictions stay, their range widens, and the
// planner does not make paces faster on it (Q39: paces only get faster after a new anchor).

public enum RunAnchor {

    /// Where an anchor came from, in the order of preference.
    public enum Source: String, Codable, Equatable, Sendable {
        case race, test, gps, measuredVO2
    }

    /// One performance: a distance in metres run in a time in seconds on a day ("yyyy-MM-dd").
    public struct Performance: Codable, Equatable, Sendable {
        public let day: String
        public let meters: Double
        public let seconds: Double
        public let source: Source

        public init(day: String, meters: Double, seconds: Double, source: Source) {
            self.day = day; self.meters = meters; self.seconds = seconds; self.source = source
        }

        var minutes: Double { seconds / 60 }
    }

    public struct Anchor: Codable, Equatable, Sendable {
        /// The VDOT the planner works from.
        public let vdot: Double
        public let source: Source
        /// The day of the performance or measurement.
        public let day: String
        /// The performance itself, when the anchor is one (nil for a measured VO₂max).
        public let performance: Performance?
        /// True after `agedAfterDays` without a hard effort: predictions widen, paces do not get faster.
        public let aged: Bool
    }

    /// Races, tests and GPS efforts older than this are not an anchor (Q35).
    public static let windowDays = 56
    /// An anchor older than this is aged (Q35).
    public static let agedAfterDays = 42
    /// Riegel's stated range for the formula, in minutes.
    public static let shortestMinutes = 3.5
    public static let longestMinutes = 230.0

    // MARK: Daniels and Gilbert

    /// The oxygen cost (ml/kg/min) of running at `metersPerMinute`.
    public static func oxygenCost(metersPerMinute v: Double) -> Double {
        -4.60 + 0.182258 * v + 0.000104 * v * v
    }

    /// The share of VO₂max a runner sustains for `minutes`.
    public static func sustainableShare(minutes t: Double) -> Double {
        0.8 + 0.1894393 * exp(-0.012778 * t) + 0.2989558 * exp(-0.1932605 * t)
    }

    /// A performance's VDOT, nil outside Riegel's and Daniels's range of efforts.
    public static func vdot(meters: Double, seconds: Double) -> Double? {
        let minutes = seconds / 60
        guard meters > 0, minutes >= shortestMinutes, minutes <= longestMinutes else { return nil }
        return oxygenCost(metersPerMinute: meters / minutes) / sustainableShare(minutes: minutes)
    }

    /// The time in seconds at which a runner of `vdot` covers `meters`: the time whose VDOT equals it, found by
    /// bisection (VDOT falls as time grows for a fixed distance).
    public static func equivalentSeconds(vdot target: Double, meters: Double) -> Double? {
        guard target > 0, meters > 0 else { return nil }
        func vdotAt(_ minutes: Double) -> Double {
            oxygenCost(metersPerMinute: meters / minutes) / sustainableShare(minutes: minutes)
        }
        var lo = 1.0, hi = 600.0
        guard vdotAt(lo) >= target, vdotAt(hi) <= target else { return nil }
        for _ in 0..<80 {
            let mid = (lo + hi) / 2
            if vdotAt(mid) > target { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2 * 60
    }

    // MARK: Riegel

    public static func riegelSeconds(from p: Performance, toMeters meters: Double) -> Double {
        p.seconds * pow(meters / p.meters, 1.06)
    }

    // MARK: The anchor

    /// The anchor on `today` from the wearer's performances and measured VO₂max (Q35), nil without either.
    /// Races and tests come before GPS efforts; within a kind, the highest VDOT wins. A measured VO₂max stands in
    /// as the VDOT itself, the way Daniels's tables treat an effective VO₂max.
    public static func resolve(performances: [Performance], measured: (day: String, value: Double)?,
                               today: String) -> Anchor? {
        func age(_ day: String) -> Int { StrengthSession.daysBetween(day, and: today) }
        let recent = performances.filter { age($0.day) >= 0 && age($0.day) <= windowDays }
        for kinds in [[Source.race, .test], [.gps]] {
            let candidates = recent.filter { kinds.contains($0.source) }
                .compactMap { p in vdot(meters: p.meters, seconds: p.seconds).map { (p, $0) } }
            if let best = candidates.max(by: { $0.1 < $1.1 }) {
                let lastHard = recent.map(\.day).max() ?? best.0.day
                return Anchor(vdot: best.1, source: best.0.source, day: best.0.day, performance: best.0,
                              aged: age(lastHard) > agedAfterDays)
            }
        }
        if let measured {
            return Anchor(vdot: measured.value, source: .measuredVO2, day: measured.day, performance: nil,
                          aged: age(measured.day) > agedAfterDays)
        }
        return nil
    }

    /// The runs among recorded sessions as GPS performances: a running sport (not walking) with a distance and a
    /// time. The whole run counts as the effort, which a hard run comes close to and an easy one stays under;
    /// the best of them anchors (`resolve`).
    public static func performances(_ runs: [(day: String, sport: String, meters: Double?, seconds: Double?)])
        -> [Performance] {
        runs.compactMap { r in
            let key = r.sport.lowercased().filter(\.isLetter)
            guard ["run", "jog", "lauf"].contains(where: key.contains), !key.contains("walk"),
                  let m = r.meters, let t = r.seconds, m > 0, t > 0 else { return nil }
            return Performance(day: r.day, meters: m, seconds: t, source: .gps)
        }
    }

    // MARK: Predictions (Q40)

    public enum RaceDistance: String, CaseIterable, Codable, Sendable {
        case fiveK, tenK, half, marathon

        public var meters: Double {
            switch self {
            case .fiveK: return 5_000
            case .tenK: return 10_000
            case .half: return 21_097.5
            case .marathon: return 42_195
            }
        }
    }

    public struct Prediction: Codable, Equatable, Sendable {
        public let distance: RaceDistance
        /// The likely time and its range, in seconds.
        public let seconds: Double
        public let fastest: Double
        public let slowest: Double
        /// The marathon's note: the models assume the long runs to hold the pace.
        public let needsLongRuns: Bool
    }

    /// The narrowest a range gets on each side when the two models agree closely, and the extra on each side for
    /// an aged anchor. NOOP's own choices, stated in the plan's sources check as such.
    public static let minimumSpread = 0.015
    public static let agedSpread = 0.03

    /// Predictions from the anchor for 5 km to the marathon (Q40). A performance anchor uses both models; a
    /// measured VO₂max only Daniels's, since Riegel needs a performance.
    public static func predictions(_ anchor: Anchor) -> [Prediction] {
        RaceDistance.allCases.compactMap { d in
            guard let daniels = equivalentSeconds(vdot: anchor.vdot, meters: d.meters) else { return nil }
            var times = [daniels]
            if let p = anchor.performance {
                let riegel = riegelSeconds(from: p, toMeters: d.meters)
                if riegel / 60 <= longestMinutes { times.append(riegel) }
            }
            let mid = times.reduce(0, +) / Double(times.count)
            let pad = minimumSpread + (anchor.aged ? agedSpread : 0)
            let fastest = min(times.min()!, mid * (1 - pad))
            let slowest = max(times.max()!, mid * (1 + pad))
            return Prediction(distance: d, seconds: mid, fastest: fastest, slowest: slowest,
                              needsLongRuns: d == .marathon)
        }
    }

    // MARK: Pace zones (Q36)

    public enum Zone: String, CaseIterable, Codable, Sendable {
        case easy, marathon, threshold, interval
    }

    /// The share of VDOT each zone runs at, after the intensities in Daniels's Running Formula: easy 59 to 74 %,
    /// marathon 75 to 84 %, threshold 83 to 88 %, interval 95 to 100 %.
    public static func share(_ zone: Zone) -> ClosedRange<Double> {
        switch zone {
        case .easy: return 0.59...0.74
        case .marathon: return 0.75...0.84
        case .threshold: return 0.83...0.88
        case .interval: return 0.95...1.00
        }
    }

    /// The speed (metres per minute) at which running costs `vo2`: the positive root of the oxygen cost.
    public static func speed(forOxygenCost vo2: Double) -> Double {
        let a = 0.000104, b = 0.182258, c = -4.60 - vo2
        return (-b + (b * b - 4 * a * c).squareRoot()) / (2 * a)
    }

    /// A zone's pace range in seconds per kilometre, slowest first.
    public static func pace(_ zone: Zone, vdot: Double) -> ClosedRange<Double> {
        let s = share(zone)
        let slow = 60_000 / speed(forOxygenCost: vdot * s.lowerBound)
        let fast = 60_000 / speed(forOxygenCost: vdot * s.upperBound)
        return fast...slow
    }
}
