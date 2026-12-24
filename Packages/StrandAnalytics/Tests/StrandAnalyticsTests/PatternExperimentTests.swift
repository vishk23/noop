import XCTest
@testable import StrandAnalytics

/// Experiments on synthetic histories with known answers: leaving out a factor that costs Charge helps, leaving out one
/// that does nothing makes no difference, leaving out one that helped makes it worse, too few kept days say so, and
/// adherence counts only the days the factor is known.
final class PatternExperimentTests: XCTestCase {
    private typealias Noise = HiddenPatternsTests.Noise

    private func dayKey(_ i: Int) -> String {
        let date = Date(timeIntervalSince1970: 1_735_689_600 + Double(i) * 86_400) // 2025-01-01
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private let count = 220
    private var start: String { dayKey(count - 15) }
    private var end: String { dayKey(count - 2) }

    /// `effect` is added to the next day's Charge after the factor. During the experiment (the last 14 days but the
    /// final one) the factor is left out except on `slips` days.
    private func history(effect: Double, seed: UInt64 = 11, slips: Set<Int> = [], unknown: Set<Int> = [])
        -> HiddenPatterns.Input {
        var noise = Noise(state: seed)
        var input = HiddenPatterns.Input()
        input.days = (0..<count).map(dayKey)
        input.contextDimensions = [.init("charge"), .init("sleep"), .init("hrv")]
        let first = count - 15
        let present: [Bool] = (0..<count).map { i in
            let r = noise.next()
            if i >= first && i < count - 1 { return slips.contains(i - first) }
            return r < 0.4
        }
        var charge = [Double](repeating: 60, count: count)
        var sleep = [Double](repeating: 420, count: count)
        var hrv = [Double](repeating: 50, count: count)
        for i in 0..<count {
            charge[i] = 60 + 6 * noise.normal()
            sleep[i] = 420 + 30 * noise.normal()
            hrv[i] = 50 + 6 * noise.normal()
            if i > 0, present[i - 1] { charge[i] += effect }
        }
        var map: [String: Bool] = [:]
        for i in 0..<count where !unknown.contains(i - first) { map[dayKey(i)] = present[i] }
        input.features["alcohol"] = map
        input.outcomes["charge"] = Dictionary(uniqueKeysWithValues: (0..<count).map { (dayKey($0), charge[$0]) })
        for i in 0..<count { input.context[dayKey(i)] = [charge[i], sleep[i], hrv[i]] }
        return input
    }

    private func evaluate(_ input: HiddenPatterns.Input) -> PatternExperiment.Result {
        PatternExperiment.evaluate(input: input, feature: "alcohol", outcome: "charge", lag: 1, intended: false,
                                   start: start, end: end, higherIsBetter: true)
    }

    func testLeavingOutAFactorThatCostsChargeHelps() {
        let r = evaluate(history(effect: -12))
        XCTAssertEqual(r.verdict, .helped, "\(r)")
        XCTAssertEqual(r.keptDays, 14)
        XCTAssertEqual(r.knownDays, 14)
        XCTAssertGreaterThanOrEqual(r.pairs, PatternExperiment.minimumPairs)
        XCTAssertGreaterThan(r.difference ?? 0, 6)
    }

    func testLeavingOutAFactorThatHelpedIsWorse() {
        XCTAssertEqual(evaluate(history(effect: 12)).verdict, .worse)
    }

    func testAFactorWithoutEffectMostlyMakesNoDifference() {
        let verdicts = (1...40).map { evaluate(history(effect: 0, seed: UInt64($0) &* 7_919)).verdict }
        let claims = verdicts.filter { $0 == .helped || $0 == .worse }.count
        // The bar is 0.1 two-sided with a minimum size: about one false claim in ten, never a habit.
        XCTAssertLessThanOrEqual(claims, 7, "\(verdicts)")
        XCTAssertEqual(verdicts.filter { $0 == .tooFewDays }.count, 0, "\(verdicts)")
    }

    func testTooFewKeptDaysSaySo() {
        let r = evaluate(history(effect: -12, slips: Set(0..<11)))
        XCTAssertEqual(r.verdict, .tooFewDays)
        XCTAssertEqual(r.keptDays, 3)
        XCTAssertNil(r.pValue)
    }

    func testAdherenceCountsOnlyKnownDays() {
        let input = history(effect: 0, slips: [0, 1], unknown: [5, 6, 7])
        let a = PatternExperiment.adherence(input: input, feature: "alcohol", intended: false, start: start, end: end)
        XCTAssertEqual(a.known, 11)
        XCTAssertEqual(a.kept, 9)
        // The opposite intention counts the other days.
        let b = PatternExperiment.adherence(input: input, feature: "alcohol", intended: true, start: start, end: end)
        XCTAssertEqual(b.kept, 2)
    }

    func testAnUnknownFactorOrOutcomeIsTooFewDays() {
        let input = history(effect: -12)
        XCTAssertEqual(PatternExperiment.evaluate(input: input, feature: "coffee", outcome: "charge", lag: 1,
                                                  intended: false, start: start, end: end, higherIsBetter: true).verdict,
                       .tooFewDays)
        XCTAssertEqual(PatternExperiment.evaluate(input: input, feature: "alcohol", outcome: "hrv", lag: 1,
                                                  intended: false, start: start, end: end, higherIsBetter: true).verdict,
                       .tooFewDays)
    }

    func testLowerIsBetterTurnsTheVerdict() {
        // Resting heart rate going up after the factor: leaving it out lowers it, which is better.
        var input = history(effect: 0)
        let rising = history(effect: 12)
        input.outcomes["rhr"] = rising.outcomes["charge"]
        let r = PatternExperiment.evaluate(input: input, feature: "alcohol", outcome: "rhr", lag: 1, intended: false,
                                           start: start, end: end, higherIsBetter: false)
        XCTAssertEqual(r.verdict, .helped, "\(r)")
    }

    func testComparisonDaysComeOnlyFromBeforeTheStart() {
        // The same history evaluated twice gives the same answer, and no experiment day serves as a comparison: a
        // window starting at the first day has nothing before it.
        let input = history(effect: -12)
        XCTAssertEqual(evaluate(input), evaluate(input))
        let early = PatternExperiment.evaluate(input: input, feature: "alcohol", outcome: "charge", lag: 1,
                                               intended: false, start: dayKey(0), end: end, higherIsBetter: true)
        XCTAssertEqual(early.verdict, .tooFewDays)
    }

    func testComparisonDaysComeOnlyFromAfterTheFind() {
        // The days before the find made it; comparing with them again credits the experiment with the return to the
        // usual (review B5). A find dated the day before the start leaves no comparison day at all.
        let input = history(effect: -12)
        let all = PatternExperiment.evaluate(input: input, feature: "alcohol", outcome: "charge", lag: 1,
                                             intended: false, start: start, end: end, higherIsBetter: true)
        let after = PatternExperiment.evaluate(input: input, feature: "alcohol", outcome: "charge", lag: 1,
                                               intended: false, start: start, end: end, higherIsBetter: true,
                                               foundDay: dayKey(count - 60))
        let none = PatternExperiment.evaluate(input: input, feature: "alcohol", outcome: "charge", lag: 1,
                                              intended: false, start: start, end: end, higherIsBetter: true,
                                              foundDay: dayKey(count - 16))
        XCTAssertGreaterThanOrEqual(all.pairs, after.pairs)
        XCTAssertEqual(none.pairs, 0)
        XCTAssertEqual(none.verdict, .tooFewDays)
    }
}
