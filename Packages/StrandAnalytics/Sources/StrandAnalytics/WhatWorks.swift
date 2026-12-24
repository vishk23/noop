import Foundation

// WhatWorks.swift — "What works for you" (Training Load plan §9.3 Paket 5, Q50 to Q52, Q75; release C).
//
// For each pair (a factor from before a session, such as alcohol the evening before, and an outcome measured
// against the wearer's own trend, such as the session's strength against that lift's course), the sessions with the
// factor are compared with those without it:
//   - nothing before `firstImpressionSessions` sessions with at least `minimumPerSide` on each side;
//   - from then a first impression: the difference with its range, never called clear;
//   - "clear for you" from `clearSessions` sessions, when the one significance rule (`SignificanceRule`, the same
//     Benjamini–Hochberg family correction every surface uses) finds the pair clear at this week's evaluation AND
//     at each of the three weekly evaluations before it (Q75: it must hold four weeks). It is withdrawn as soon as
//     it stops holding.
// The simulation behind these thresholds (`Tools/what_works_simulation.py`, plan §9.6): with no real effect about
// 4 % of wearers would see one wrong clear finding; a medium effect is found about one time in six. So "still
// unclear" is the usual answer, and the words say so.
// Outcomes must be against the wearer's own trend and factors from before the session; illness and lighter weeks
// are left out by the caller (Q50). Each test first adjusts the outcomes for weekday and the value before
// (`WhatWorksFeed.adjusted`, Q75), fitted only on the sessions up to the evaluation's own day.

public enum WhatWorks {

    public static let firstImpressionSessions = 20
    public static let clearSessions = 40
    public static let minimumPerSide = 8
    /// Weekly evaluations a clear finding must hold for: this week and the three before.
    public static let holdWeeks = 4

    /// One session's outcome against the wearer's own trend (positive is better), on a day.
    public struct Session: Equatable, Sendable {
        public let day: String
        public let value: Double
        public init(day: String, value: Double) { self.day = day; self.value = value }
    }

    /// One pair: its id and the session days the factor was present.
    public struct Pair: Equatable, Sendable {
        public let id: String
        public let factorDays: Set<String>
        public let sessions: [Session]
        public init(id: String, factorDays: Set<String>, sessions: [Session]) {
            self.id = id; self.factorDays = factorDays; self.sessions = sessions
        }
    }

    public enum Stage: String, Codable, Sendable {
        /// Too few sessions, or too few on one side.
        case notEnough
        /// A first impression: the range only.
        case firstImpression
        /// Enough sessions but no finding that holds.
        case unclear
        /// Clear for this wearer, held four weeks.
        case clear
    }

    public struct Finding: Codable, Equatable, Sendable {
        public let id: String
        public let stage: Stage
        /// Mean with the factor minus mean without, and its 95 % range; nil while not enough.
        public let difference: Double?
        public let low: Double?
        public let high: Double?
        public let sessionsWith: Int
        public let sessionsWithout: Int
    }

    struct Test { let p: Double; let diff: Double; let low: Double; let high: Double; let nWith: Int; let nWithout: Int }

    static func test(_ pair: Pair, through day: String) -> Test? {
        // Adjusted for weekday and the value before with the sessions up to `day` only (Q75: the past alone).
        let s = WhatWorksFeed.adjusted(pair.sessions.filter { $0.day <= day })
        let with = s.filter { pair.factorDays.contains($0.day) }.map(\.value)
        let without = s.filter { !pair.factorDays.contains($0.day) }.map(\.value)
        guard with.count >= minimumPerSide, without.count >= minimumPerSide else { return nil }
        let m1 = with.reduce(0, +) / Double(with.count), m2 = without.reduce(0, +) / Double(without.count)
        let v1 = BehaviorInsights.sampleVariance(with, mean: m1), v2 = BehaviorInsights.sampleVariance(without, mean: m2)
        let se = (v1 / Double(with.count) + v2 / Double(without.count)).squareRoot()
        let p = BehaviorInsights.welchP(m1: m1, v1: v1, n1: with.count, m2: m2, v2: v2, n2: without.count)
        return Test(p: p, diff: m1 - m2, low: m1 - m2 - 1.96 * se, high: m1 - m2 + 1.96 * se,
                    nWith: with.count, nWithout: without.count)
    }

    /// Which pairs the family rule finds clear with the data up to `day`.
    static func clearAt(_ pairs: [Pair], through day: String) -> Set<String> {
        let tests = pairs.map { test($0, through: day) }
        let eligible = pairs.indices.filter { tests[$0] != nil && pairs[$0].sessions.filter { $0.day <= day }.count >= clearSessions }
        let decided = SignificanceRule.benjaminiHochberg(eligible.map { tests[$0]!.p }, q: SignificanceRule.fdrQ)
        return Set(zip(eligible, decided).compactMap { $1 ? pairs[$0].id : nil })
    }

    /// Every pair's finding on `today`.
    public static func evaluate(_ pairs: [Pair], today: String) -> [Finding] {
        let checkpoints = (0..<holdWeeks).map { WeeklyDigestEngine.addDays(today, -7 * $0) }
        let clearEach = checkpoints.map { clearAt(pairs, through: $0) }
        return pairs.map { pair in
            let count = pair.sessions.filter { $0.day <= today }.count
            guard count >= firstImpressionSessions, let t = test(pair, through: today) else {
                let s = pair.sessions.filter { $0.day <= today }
                let nWith = s.filter { pair.factorDays.contains($0.day) }.count
                return Finding(id: pair.id, stage: .notEnough, difference: nil, low: nil, high: nil,
                               sessionsWith: nWith, sessionsWithout: s.count - nWith)
            }
            let stage: Stage
            if count < clearSessions { stage = .firstImpression }
            else if clearEach.allSatisfy({ $0.contains(pair.id) }) { stage = .clear }
            else { stage = .unclear }
            return Finding(id: pair.id, stage: stage, difference: t.diff, low: t.low, high: t.high,
                           sessionsWith: t.nWith, sessionsWithout: t.nWithout)
        }
    }
}
