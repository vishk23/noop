import Foundation

// MARK: - One significance rule for every "is this real?" (Training Load plan §9.3 Paket 0, Q53)
//
// Before this, four places decided differently whether a pattern was worth saying: the habit ranker corrected with
// Benjamini–Hochberg at q 0.10, the coach's journal analysis with Bonferroni, and "what correlates", the comparison,
// the Mind section and Insights with a fixed |r| ≥ 0.3. The same pair could be "clear" on one screen and "no clear
// relationship" on another. Now every surface asks this one rule:
//   - a family of tests (everything one screen or one analysis looks at in one go) is corrected together with
//     Benjamini–Hochberg at q = 0.10, the rule the ranker already used;
//   - a test needs enough data before it may count at all: `minimumPairs` paired days for a correlation, the
//     group size `BehaviorInsights.minGroupForSignificance` for a with/without comparison;
//   - a single correlation shown on its own is a family of one.
// How strong a relationship is (the words "weak", "moderate", "strong") still comes from |r|; whether it is said to be
// there at all comes only from here.

public enum SignificanceRule {
    /// The false-discovery rate every family is corrected at.
    public static let fdrQ = 0.10
    /// Paired days a test needs before it can be called clear.
    public static let minimumPairs = 7

    /// Which tests of one family are clear, in input order: Benjamini–Hochberg at `fdrQ` over the p-values of the
    /// tests with enough data (`pairs` at least `minimum`); a test with too little is never clear and does not
    /// enlarge the family.
    public static func clear(pValues: [Double], pairs: [Int], minimum: Int = minimumPairs) -> [Bool] {
        precondition(pValues.count == pairs.count)
        let eligible = pValues.indices.filter { pairs[$0] >= minimum && pValues[$0].isFinite }
        let decided = benjaminiHochberg(eligible.map { pValues[$0] }, q: fdrQ)
        var out = Array(repeating: false, count: pValues.count)
        for (k, i) in eligible.enumerated() { out[i] = decided[k] }
        return out
    }

    /// Which correlations of one family are clear.
    public static func clear(_ correlations: [Correlation]) -> [Bool] {
        clear(pValues: correlations.map(\.pApprox), pairs: correlations.map(\.n))
    }

    /// One correlation shown on its own (a family of one).
    public static func isClear(_ c: Correlation) -> Bool { clear([c]).first ?? false }

    /// Benjamini–Hochberg step-up procedure. Returns, per input p-value (same order), whether it is
    /// rejected (a discovery) at false-discovery rate `q`: sort ascending, find the largest rank k with
    /// p(k) <= k/m * q, and reject every hypothesis ranked <= k. Ties share the verdict of the tied
    /// group, so equal p-values are never split. Non-finite p-values are never rejected but still
    /// count towards m.
    public static func benjaminiHochberg(_ pValues: [Double], q: Double) -> [Bool] {
        let m = pValues.count
        guard m > 0 else { return [] }
        let order = pValues.indices.sorted { pValues[$0] < pValues[$1] }
        var cutoff = -1   // largest 0-based sorted position that passes
        for (pos, i) in order.enumerated() where pValues[i].isFinite {
            if pValues[i] <= Double(pos + 1) / Double(m) * q { cutoff = pos }
        }
        var out = [Bool](repeating: false, count: m)
        guard cutoff >= 0 else { return out }
        let cutP = pValues[order[cutoff]]
        for i in pValues.indices where pValues[i].isFinite && pValues[i] <= cutP { out[i] = true }
        return out
    }

    /// BH-adjusted p-values (q-values), same order as the input, monotone and capped at 1. A test is
    /// rejected at level q exactly when its adjusted value is <= q.
    public static func adjusted(_ pValues: [Double]) -> [Double] {
        let m = pValues.count
        guard m > 0 else { return [] }
        let order = pValues.indices.sorted { pValues[$0] < pValues[$1] }
        var out = [Double](repeating: 1, count: m)
        var running = 1.0
        for pos in stride(from: m - 1, through: 0, by: -1) {
            let i = order[pos]
            guard pValues[i].isFinite else { continue }
            running = Swift.min(running, pValues[i] * Double(m) / Double(pos + 1))
            out[i] = Swift.min(1, running)
        }
        return out
    }
}
