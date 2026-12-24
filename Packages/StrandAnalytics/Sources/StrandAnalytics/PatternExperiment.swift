import Foundation

/// The verdict on an experiment that grew out of a hidden pattern (memory coach plan 2026-12-12, package 8): the wearer
/// tried doing something (or leaving it out) for `durationDays`, and the days they kept to it are compared with the
/// most similar days before the experiment that went the old way. The matching is the hidden pattern search's own
/// (`HiddenPatterns.Indexed`: same weekday group, each comparison day once, the morning they started from), so a
/// week of good sleep weather is not credited to the experiment.
public enum PatternExperiment {
    /// How long an experiment runs (owner decision 2026-12-12).
    public static let durationDays = 14
    /// Kept days with a usable comparison below this are too few to say anything.
    public static let minimumPairs = 5
    /// A difference counts only when it is at least this share of the outcome's usual spread...
    public static let minimumEffect = 0.25
    /// ...and this unlikely by chance. Looser than the search's bar on purpose: this is one planned question, not a
    /// search among thousands, and a two-week test cannot carry more. At 0.2 a factor without any effect was called
    /// helpful or harmful in 8 of 20 synthetic histories; at 0.1 that falls to the rate the tests pin.
    public static let significance = 0.1
    /// At most this many experiments at once.
    public static let maximumRunning = 3

    public enum Verdict: String, Sendable, Equatable {
        case helped, noDifference, worse, tooFewDays
    }

    public struct Result: Sendable, Equatable {
        public let verdict: Verdict
        /// Days of the experiment the wearer kept to it, and the days it ran with something known.
        public let keptDays: Int
        public let knownDays: Int
        /// Kept days compared with a similar day before.
        public let pairs: Int
        /// The mean difference in the outcome's own units, kept day minus comparison day; nil without pairs.
        public let difference: Double?
        public let pValue: Double?
    }

    /// Whether the experiment's days kept to it: `intended` true means the factor was meant to happen, false that it
    /// was meant to be left out. Days of `start...end` (inclusive day keys) where the factor is known.
    public static func adherence(input: HiddenPatterns.Input, feature: String, intended: Bool,
                                 start: String, end: String) -> (kept: Int, known: Int) {
        let map = input.features[feature] ?? [:]
        var kept = 0, known = 0
        for day in input.days where day >= start && day <= end {
            guard let value = map[day] else { continue }
            known += 1
            if value == intended { kept += 1 }
        }
        return (kept, known)
    }

    /// The verdict for one experiment. `higherIsBetter` says which way the outcome should move. `foundDay` is the day
    /// the pattern was found: comparison days come only from after it, since the days before are the ones whose chance
    /// lows made the find, and comparing with them again credits the experiment with the return to the usual
    /// (regression to the mean, review B5).
    public static func evaluate(input: HiddenPatterns.Input, feature: String, outcome outcomeName: String, lag: Int,
                                intended: Bool, start: String, end: String, higherIsBetter: Bool,
                                foundDay: String? = nil) -> Result {
        let count = adherence(input: input, feature: feature, intended: intended, start: start, end: end)
        let index = HiddenPatterns.Indexed(input)
        guard let firstDay = input.days.firstIndex(where: { $0 >= start }),
              let factor = index.features[feature], let outcome = index.outcomes[outcomeName] else {
            return Result(verdict: .tooFewDays, keptDays: count.kept, knownDays: count.known, pairs: 0,
                          difference: nil, pValue: nil)
        }
        // The kept days, and for each the most similar day between the find and the start that went the old way, used
        // once.
        var used = Set<Int>()
        var diffs: [Double] = []
        for i in input.days.indices where input.days[i] >= start && input.days[i] <= end && factor[i] == intended {
            guard let value = index.outcome(outcome, at: i + lag),
                  let j = index.near[i].first(where: { j in
                      j + lag < firstDay && foundDay.map { input.days[j] > $0 } != false && factor[j] == !intended
                          && !used.contains(j) && outcome[j + lag] != nil
                  }),
                  let other = outcome[j + lag] else { continue }
            used.insert(j)
            diffs.append(value - other)
        }
        guard diffs.count >= minimumPairs else {
            return Result(verdict: .tooFewDays, keptDays: count.kept, knownDays: count.known, pairs: diffs.count,
                          difference: diffs.isEmpty ? nil : diffs.reduce(0, +) / Double(diffs.count), pValue: nil)
        }
        let n = Double(diffs.count)
        let mean = diffs.reduce(0, +) / n
        let variance = diffs.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / (n - 1)
        let p = variance <= 0 ? (mean == 0 ? 1 : 0) : StudentT.twoSidedP(t: mean / (variance / n).squareRoot(), df: n - 1)
        let better = higherIsBetter ? mean : -mean
        let spread = index.spreadOf[outcomeName] ?? 0
        let verdict: Verdict
        if p < significance, spread > 0, abs(mean) >= minimumEffect * spread {
            verdict = better > 0 ? .helped : .worse
        } else {
            verdict = .noDifference
        }
        return Result(verdict: verdict, keptDays: count.kept, knownDays: count.known, pairs: diffs.count,
                      difference: mean, pValue: p)
    }
}
