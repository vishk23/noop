import Foundation

// FitnessProfile.swift — "Your fitness" (Training Load plan §9.3 Paket 4, Q30, Q33, Q34 as replaced by Q74;
// release C). Each dimension is compared with the wearer's own value of about eight weeks ago, never with other
// people, and there is no total and no weighting:
//   - endurance: the measured VO₂max (`MeasuredVO2`, never an estimate);
//   - strength: the estimated maximum of the main lifts, against the wearer's own history;
//   - everyday movement: average daily steps over four weeks;
//   - body (off by default, never in the headline): waist to height.
// The headline is the dimension that changed most beyond what its measurement can tell apart (Q74, Q75): "Endurance:
// better than eight weeks ago". A change smaller than the smallest change a dimension can show is "about the same".
// The smallest changes are NOOP's own round figures, named here as such: 1.5 ml/kg/min for VO₂max (about the spread
// of repeated watch or field tests), 2.5 % for the strength estimate, 10 % for daily steps, 0.01 for waist to height.

public enum FitnessProfile {

    public enum Dimension: String, Codable, CaseIterable, Sendable {
        case endurance, strength, movement, body
    }

    public enum Direction: String, Codable, Sendable {
        case better, same, worse, unknown
    }

    /// One dimension's value now and about eight weeks ago.
    public struct Reading: Codable, Equatable, Sendable {
        public let dimension: Dimension
        public let now: Double?
        public let before: Double?

        public init(dimension: Dimension, now: Double?, before: Double?) {
            self.dimension = dimension; self.now = now; self.before = before
        }
    }

    public struct Change: Codable, Equatable, Sendable {
        public let dimension: Dimension
        public let direction: Direction
        /// The change against before, as a share of before (0.05 is 5 %), nil without both values.
        public let relative: Double?
    }

    public struct Profile: Codable, Equatable, Sendable {
        public let changes: [Change]
        /// The dimension that leads, nil when none changed beyond its smallest change.
        public let headline: Change?
    }

    /// How many weeks back "before" is.
    public static let compareWeeks = 8

    /// The smallest change each dimension can tell apart (NOOP's own figures, see the header).
    public static func smallestChange(_ d: Dimension, before: Double) -> Double {
        switch d {
        case .endurance: return 1.5
        case .strength: return before * 0.025
        case .movement: return before * 0.10
        case .body: return 0.01
        }
    }

    /// Whether a higher value is better: waist to height is the one dimension where lower is better.
    static func higherIsBetter(_ d: Dimension) -> Bool { d != .body }

    public static func change(_ r: Reading) -> Change {
        guard let now = r.now, let before = r.before, before > 0 else {
            return Change(dimension: r.dimension, direction: .unknown, relative: nil)
        }
        let delta = now - before
        let relative = delta / before
        guard abs(delta) >= smallestChange(r.dimension, before: before) else {
            return Change(dimension: r.dimension, direction: .same, relative: relative)
        }
        let up = delta > 0
        return Change(dimension: r.dimension, direction: up == higherIsBetter(r.dimension) ? .better : .worse,
                      relative: relative)
    }

    /// The profile: every shown dimension's change, and the one that leads. The body dimension is shown only when
    /// the wearer turned it on, and never leads.
    public static func profile(_ readings: [Reading], showBody: Bool = false) -> Profile {
        let shown = readings.filter { $0.dimension != .body || showBody }
        let changes = shown.map(change)
        let headline = changes.filter { $0.dimension != .body && ($0.direction == .better || $0.direction == .worse) }
            .max { abs($0.relative ?? 0) < abs($1.relative ?? 0) }
        return Profile(changes: changes, headline: headline)
    }

    // MARK: Readings from the wearer's data

    /// The days that count as "now" (the last four weeks) and "before" (four weeks around eight weeks ago).
    static func windows(today: String) -> (now: ClosedRange<String>, before: ClosedRange<String>) {
        func back(_ n: Int) -> String { WeeklyDigestEngine.addDays(today, -n) }
        return (back(27)...today, back(69)...back(42))
    }

    /// Endurance from the measured VO₂max series: the latest reading now, and the latest one at least eight
    /// weeks old (within four weeks of that).
    public static func endurance(_ series: [(day: String, value: Double)], today: String) -> Reading {
        let w = windows(today: today)
        let now = series.filter { w.now.contains($0.day) }.max { $0.day < $1.day }?.value
        let before = series.filter { w.before.contains($0.day) }.max { $0.day < $1.day }?.value
        return Reading(dimension: .endurance, now: now, before: before)
    }

    /// Everyday movement: average daily steps now against before, each from at least two weeks of days.
    public static func movement(_ steps: [(day: String, value: Double)], today: String) -> Reading {
        let w = windows(today: today)
        func average(_ r: ClosedRange<String>) -> Double? {
            let v = steps.filter { r.contains($0.day) && $0.value > 0 }.map(\.value)
            return v.count >= 14 ? v.reduce(0, +) / Double(v.count) : nil
        }
        return Reading(dimension: .movement, now: average(w.now), before: average(w.before))
    }

    /// Strength: for each exercise lifted in both windows, its best estimated maximum now against before; the
    /// median of those ratios, from at least two exercises, as a change on a base of 100.
    public static func strength(_ histories: [[ExercisePerformancePoint]], today: String) -> Reading {
        let w = windows(today: today)
        let ratios = histories.compactMap { points -> Double? in
            let now = points.filter { w.now.contains($0.day) }.compactMap(\.bestE1RMKg).max()
            let before = points.filter { w.before.contains($0.day) }.compactMap(\.bestE1RMKg).max()
            guard let now, let before, before > 0 else { return nil }
            return now / before
        }.sorted()
        guard ratios.count >= 2 else { return Reading(dimension: .strength, now: nil, before: nil) }
        let mid = ratios.count / 2
        let median = ratios.count % 2 == 0 ? (ratios[mid - 1] + ratios[mid]) / 2 : ratios[mid]
        return Reading(dimension: .strength, now: 100 * median, before: 100)
    }
}
