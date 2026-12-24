import Foundation

// BlockStrength.swift — the strength half of the block report (Training Load plan §9.3 Paket 2, Q27, Q46): the
// estimated maximum of each main lift at the start of a block against its end, an honest "unclear" where the log
// cannot tell, and the suggestion for the next block (carry on, adjust, or a new goal). `BlockReport` in
// StrandTraining keeps the counts (sessions, sets, load); the estimated maximum lives here with the rest of the
// strength analytics, so there is one answer to "how strong" (`ExercisePerformancePoint.bestE1RMKg`).
//
//   - Main lifts: the up to four exercises with the most sessions inside the block, each with at least two.
//   - Start: the best estimate in the block's first 14 days, or failing that the 28 days before it began.
//     End: the best estimate in its last 14 days. A lift without both is "unclear".
//   - A change smaller than `FitnessProfile.smallestChange(.strength)` (2.5 %) is "about the same"; the block's own
//     verdict is the median of its lifts' ratios, from at least two lifts, otherwise unclear.
//   - Suggestion: fewer than 60 % of the planned sessions done says adjust the plan to the week that is really
//     there; stronger says carry on; the same says adjust the stimulus; weaker says adjust and look at recovery;
//     unclear says carry on and measure (log weights and repetitions on the main lifts). "New goal" is offered when
//     the block was stronger and the wearer's own strength goal is reached (the caller knows the goal).
//
// Analysis migration required: no. Worked out from the log when shown, nothing stored.

public enum BlockStrength {

    public enum Direction: String, Codable, Sendable { case stronger, same, weaker, unclear }
    public enum Suggestion: String, Codable, Sendable { case carryOn, adjustWeek, adjustStimulus, adjustRecovery, measure, newGoal }

    public struct Lift: Codable, Equatable, Sendable {
        public let index: Int
        public let startKg: Double?
        public let endKg: Double?
        public let direction: Direction
        /// End against start as a share of start (0.05 is 5 %), nil without both.
        public let relative: Double?
    }

    public struct Verdict: Codable, Equatable, Sendable {
        public let lifts: [Lift]
        public let direction: Direction
        public let relative: Double?
    }

    public static let edgeDays = 14
    public static let beforeDays = 28
    public static let mainLifts = 4

    static func add(_ day: String, _ n: Int) -> String { WeeklyDigestEngine.addDays(day, n) }

    /// The verdict for a block from `from` to `to` (both included) over the lift histories, one list per exercise;
    /// each lift's `index` is its position in `histories`, so the caller can name it.
    public static func verdict(_ histories: [[ExercisePerformancePoint]], from: String, to: String) -> Verdict {
        struct Candidate { let index: Int; let inside: [ExercisePerformancePoint]; let all: [ExercisePerformancePoint] }
        var candidates: [Candidate] = []
        for (i, points) in histories.enumerated() {
            let inside = points.filter { $0.day >= from && $0.day <= to }
            if inside.count >= 2 { candidates.append(Candidate(index: i, inside: inside, all: points)) }
        }
        candidates.sort { $0.inside.count != $1.inside.count ? $0.inside.count > $1.inside.count : $0.index < $1.index }
        let ranked = candidates.prefix(mainLifts)
        let firstEnd = min(add(from, edgeDays - 1), to)
        let lastStart = max(add(to, -(edgeDays - 1)), from)
        let lifts: [Lift] = ranked.map { lift in
            let inFirst: Double? = lift.inside.filter { $0.day <= firstEnd }.compactMap { $0.bestE1RMKg }.max()
            let beforeFrom = add(from, -beforeDays)
            let before: Double? = lift.all.filter { $0.day < from && $0.day >= beforeFrom }.compactMap { $0.bestE1RMKg }.max()
            // The edges must not overlap: in a block shorter than both edges together, the start comes from the
            // weeks before it, and without those the block is unclear.
            let overlap = lastStart <= firstEnd
            let early = overlap ? before : (inFirst ?? before)
            let late: Double? = lift.inside.filter { $0.day >= lastStart }.compactMap { $0.bestE1RMKg }.max()
            guard let s = early, let e = late, s > 0 else {
                return Lift(index: lift.index, startKg: early, endKg: late, direction: .unclear, relative: nil)
            }
            let r = e / s - 1
            return Lift(index: lift.index, startKg: s, endKg: e, direction: direction(r), relative: r)
        }
        let ratios = lifts.compactMap(\.relative).sorted()
        guard ratios.count >= 2 else { return Verdict(lifts: lifts, direction: .unclear, relative: nil) }
        let mid = ratios.count / 2
        let median = ratios.count % 2 == 0 ? (ratios[mid - 1] + ratios[mid]) / 2 : ratios[mid]
        return Verdict(lifts: lifts, direction: direction(median), relative: median)
    }

    static func direction(_ relative: Double) -> Direction {
        let smallest = FitnessProfile.smallestChange(.strength, before: 1)
        return relative >= smallest ? .stronger : (relative <= -smallest ? .weaker : .same)
    }

    /// The suggestion for the next block (see the header). `done` and `planned` are the block's sessions.
    public static func suggestion(_ verdict: Verdict, done: Int, planned: Int?, goalReached: Bool = false) -> Suggestion {
        if let planned, planned > 0, Double(done) / Double(planned) < 0.6 { return .adjustWeek }
        switch verdict.direction {
        case .stronger: return goalReached ? .newGoal : .carryOn
        case .same: return .adjustStimulus
        case .weaker: return .adjustRecovery
        case .unclear: return .measure
        }
    }

    /// Protein over the block (Q50's "works over weeks"): the mean grams per kilogram of body weight a day over
    /// the days with food logged, nil with fewer than seven such days or no weight.
    public static func proteinPerKg(_ dailyGrams: [(day: String, grams: Double)], weightKg: Double?,
                                    from: String, to: String) -> Double? {
        let days = dailyGrams.filter { $0.day >= from && $0.day <= to && $0.grams > 0 }
        guard days.count >= 7, let w = weightKg, w > 0 else { return nil }
        return days.map(\.grams).reduce(0, +) / Double(days.count) / w
    }
}
