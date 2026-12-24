import XCTest
@testable import StrandAnalytics

/// The hidden pattern search on synthetic histories with known answers: injected effects are found (several, of
/// different outcomes and lags), noise is not, a factor that only follows a bad morning is not mistaken for a cause,
/// and an effect that stops is rejected by the days after it was found.
final class HiddenPatternsTests: XCTestCase {
    /// A deterministic noise source (64-bit LCG), so every run sees the same history.
    struct Noise {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53)
        }
        /// Roughly normal, mean 0 and spread 1 (sum of twelve uniforms).
        mutating func normal() -> Double { (0..<12).reduce(0.0) { acc, _ in acc + next() } - 6 }
    }

    private func dayKey(_ i: Int) -> String {
        let date = Date(timeIntervalSince1970: 1_735_689_600 + Double(i) * 86_400) // 2025-01-01
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// A history of `count` days: Charge, HRV and sleep with their own noise and some carry-over from the day before,
    /// factors on random days, and `effects` adding to an outcome `lag` days after a factor.
    private func history(count: Int = 360, seed: UInt64 = 7, noiseFactors: Int = 0,
                         effects: [(feature: String, outcome: String, lag: Int, size: Double, until: Int?)] = [],
                         share: [String: Double] = [:], followsLowCharge: String? = nil) -> HiddenPatterns.Input {
        var noise = Noise(state: seed)
        var input = HiddenPatterns.Input()
        input.days = (0..<count).map(dayKey)
        input.contextDimensions = [.init("charge"), .init("hrv"), .init("sleep"), .init("weekend", weight: 0.5)]
        var names = Set(effects.map(\.feature)).union(share.keys)
        for k in 0..<noiseFactors { names.insert("noise\(k)") }
        if let followsLowCharge { names.insert(followsLowCharge) }
        var present: [String: [Bool]] = [:]
        for name in names.sorted() { present[name] = (0..<count).map { _ in noise.next() < (share[name] ?? 0.3) } }
        var charge = [Double](repeating: 60, count: count)
        var hrv = [Double](repeating: 50, count: count)
        var sleep = [Double](repeating: 420, count: count)
        for i in 0..<count {
            let carry = i > 0 ? charge[i - 1] : 60
            charge[i] = 60 + 0.5 * (carry - 60) + 8 * noise.normal()
            hrv[i] = 50 + 6 * noise.normal()
            sleep[i] = 420 + 30 * noise.normal()
            for effect in effects {
                let start = i - effect.lag
                guard start >= 0, present[effect.feature]?[start] == true else { continue }
                if let until = effect.until, start >= until { continue }
                switch effect.outcome {
                case "charge": charge[i] += effect.size
                case "hrv": hrv[i] += effect.size
                default: sleep[i] += effect.size
                }
            }
        }
        if let followsLowCharge {
            // Present on days that began with a low Charge, and nothing more.
            present[followsLowCharge] = (0..<count).map { charge[$0] < 52 }
        }
        for (name, days) in present {
            input.features[name] = Dictionary(uniqueKeysWithValues: days.enumerated().map { (dayKey($0.offset), $0.element) })
        }
        input.outcomes = [
            "charge": Dictionary(uniqueKeysWithValues: charge.enumerated().map { (dayKey($0.offset), $0.element) }),
            "hrv": Dictionary(uniqueKeysWithValues: hrv.enumerated().map { (dayKey($0.offset), $0.element) }),
            "sleep": Dictionary(uniqueKeysWithValues: sleep.enumerated().map { (dayKey($0.offset), $0.element) }),
        ]
        for i in 0..<count {
            input.context[dayKey(i)] = [charge[i], hrv[i], sleep[i], (i % 7 == 5 || i % 7 == 6) ? 1 : 0]
        }
        return input
    }

    func probeHistory(seed: UInt64) -> HiddenPatterns.Input { history(seed: seed, noiseFactors: 12) }
    func probeEffect(seed: UInt64, size: Double) -> HiddenPatterns.Input {
        history(seed: seed, noiseFactors: 4, effects: [("alcohol", "charge", 1, size, nil)])
    }

    func testSeveralInjectedEffectsAreFoundWithTheirDirectionAndLag() {
        let input = history(effects: [("alcohol", "charge", 1, -12, nil), ("sauna", "sleep", 2, 30, nil),
                                      ("late_meal", "hrv", 1, -5, nil)])
        let found = HiddenPatterns.search(input)
        func test(_ f: String, _ o: String) -> HiddenPatterns.Test? {
            found.first { $0.feature == f && $0.outcome == o && $0.condition == nil }
        }
        let alcohol = test("alcohol", "charge")
        XCTAssertEqual(alcohol?.lag, 1)
        XCTAssertLessThan(alcohol?.effect ?? 0, -6)
        XCTAssertEqual(test("sauna", "sleep")?.lag, 2)
        XCTAssertGreaterThan(test("sauna", "sleep")?.effect ?? 0, 10)
        XCTAssertEqual(test("late_meal", "hrv")?.lag, 1)
        XCTAssertLessThan(test("late_meal", "hrv")?.effect ?? 0, 0)
    }

    func testTheSizeOfAnEffectIsRecoveredNotJustItsPresence() {
        for size in [-8.0, -16.0] {
            let found = HiddenPatterns.search(history(effects: [("alcohol", "charge", 1, size, nil)]))
            let effect = found.first { $0.feature == "alcohol" && $0.outcome == "charge" && $0.condition == nil }?.effect
            XCTAssertNotNil(effect, "\(size)")
            XCTAssertEqual(effect ?? 0, size, accuracy: abs(size) * 0.5, "\(size)")
        }
    }

    /// Twelve factors with no effect, 108 tests per history: Benjamini-Hochberg allows a find in roughly one history
    /// in ten, and the days after it confirm hardly any.
    func testNoiseIsRarelyFoundAndAlmostNeverConfirmed() {
        var withFind = 0, confirmed = 0
        for seed in 100..<130 as Range<UInt64> {
            let input = history(seed: seed, noiseFactors: 12)
            if !HiddenPatterns.search(input).isEmpty { withFind += 1 }
            confirmed += HiddenPatterns.findings(input).filter { $0.state == .confirmed }.count
        }
        XCTAssertLessThanOrEqual(withFind, 6, "histories with a find of 30")
        XCTAssertLessThanOrEqual(confirmed, 2, "confirmed noise in 30 histories")
    }

    func testJudgeNeedsFiveOccasionsAndTheFindsDirection() {
        let test = HiddenPatterns.Test(feature: "f", outcome: "o", lag: 1, condition: nil, effect: -10,
                                       standardized: -0.5, pairs: 20, pValue: 0.001, reverse: nil)
        XCTAssertEqual(HiddenPatterns.judge(test, forward: [-9, -12, -8, -11]), .hypothesis)
        XCTAssertEqual(HiddenPatterns.judge(test, forward: [-9, -12, -8, -11, -10]), .confirmed)
        XCTAssertEqual(HiddenPatterns.judge(test, forward: [9, 12, 8, 11, 10]), .rejected)
        XCTAssertEqual(HiddenPatterns.judge(test, forward: [-30, 25, -20, 28, -5]), .rejected, "mixed, mean near zero")
        XCTAssertEqual(HiddenPatterns.judge(test, forward: [-5, -5, -5, -5, -5]), .confirmed, "no spread")
    }

    /// A factor that only follows low mornings: with Charge carrying over, the next morning is lower too, which a
    /// plain with/without comparison would call an effect. Compared like with like, it is nothing.
    func testAFactorThatFollowsTheStateIsNotACause() {
        let input = history(followsLowCharge: "comfort_food")
        let found = HiddenPatterns.search(input)
        XCTAssertFalse(found.contains { $0.feature == "comfort_food" && $0.outcome == "charge" }, "\(found.map(\.id))")
    }

    func testABlockedPairIsNeverReported() {
        var input = history(effects: [("alcohol", "charge", 1, -12, nil)])
        input.blocked = ["alcohol|charge"]
        XCTAssertFalse(HiddenPatterns.search(input).contains { $0.feature == "alcohol" && $0.outcome == "charge" })
    }

    func testAnEffectOnlyUnderAConditionIsFoundUnderIt() {
        var input = history(count: 420, effects: [], share: ["party": 0.5])
        let weekend = Set(input.days.enumerated().filter { $0.offset % 7 == 5 || $0.offset % 7 == 6 }.map(\.element))
        input.conditions = ["weekend": weekend]
        // Party lowers the next Charge only when it was a weekend day.
        for (offset, day) in input.days.enumerated().dropLast() where input.features["party"]?[day] == true
            && weekend.contains(day) {
            input.outcomes["charge"]?[input.days[offset + 1]]? -= 15
        }
        let found = HiddenPatterns.search(input)
        XCTAssertTrue(found.contains { $0.feature == "party" && $0.condition == "weekend" && $0.effect < 0 },
                      "\(found.map(\.id))")
    }

    func testAFindThatKeepsHoldingIsConfirmedForward() throws {
        let findings = HiddenPatterns.findings(history(effects: [("alcohol", "charge", 1, -14, nil)]))
        let alcohol = try XCTUnwrap(findings.first { $0.test.feature == "alcohol" && $0.test.outcome == "charge"
            && $0.test.condition == nil })
        XCTAssertEqual(alcohol.state, .confirmed)
        XCTAssertEqual(alcohol.occasions, HiddenPatterns.confirmationOccasions)
        XCTAssertGreaterThanOrEqual(alcohol.agreeing, 4)
        XCTAssertLessThan(alcohol.foundDay, dayKey(200), "found early, then held")
    }

    func testAFindThatStopsHoldingIsRejected() throws {
        // A strong effect for the first 115 days, then none: the first search (day 120) finds it and the days after
        // it disagree.
        let findings = HiddenPatterns.findings(history(count: 400, seed: 5,
                                                       effects: [("supplement", "charge", 1, -20, 115)],
                                                       share: ["supplement": 0.4]))
        let early = try XCTUnwrap(findings.first { $0.test.feature == "supplement" && $0.test.outcome == "charge"
            && $0.test.condition == nil })
        XCTAssertLessThanOrEqual(early.foundDay, dayKey(HiddenPatterns.firstCutoffDays - 1))
        XCTAssertEqual(early.state, .rejected, "agreeing \(early.agreeing) of \(early.occasions)")
    }

    func testTooShortAHistoryHasNoFindings() {
        XCTAssertTrue(HiddenPatterns.findings(history(count: HiddenPatterns.firstCutoffDays)).isEmpty)
    }

    func testOneLagPerFactorAndOutcome() {
        let found = HiddenPatterns.search(history(effects: [("alcohol", "charge", 1, -12, nil),
                                                            ("alcohol", "charge", 2, -8, nil)]))
        let unconditional = found.filter { $0.feature == "alcohol" && $0.outcome == "charge" && $0.condition == nil }
        XCTAssertEqual(unconditional.count, 1)
    }

    /// A factor that only happens at weekends, where mornings are better anyway: matched weekday against weekday and
    /// weekend against weekend, it is no effect; without the groups it would read as one.
    func testControlsComeFromTheSameGroup() {
        var input = history(count: 420)
        let weekend = Set(input.days.enumerated().filter { $0.offset % 7 == 5 || $0.offset % 7 == 6 }.map(\.offset))
        for (offset, day) in input.days.enumerated() {
            input.features["brunch", default: [:]][day] = weekend.contains(offset)
            if offset > 0, weekend.contains(offset - 1) { input.outcomes["charge"]?[day]? += 12 }
            input.context[day] = Array(input.context[day]!.prefix(3))
        }
        input.contextDimensions = Array(input.contextDimensions.prefix(3))
        let ungrouped = HiddenPatterns.search(input)
        XCTAssertTrue(ungrouped.contains { $0.feature == "brunch" && $0.outcome == "charge" }, "the trap is real")
        for (offset, day) in input.days.enumerated() { input.group[day] = weekend.contains(offset) ? 1 : 0 }
        XCTAssertFalse(HiddenPatterns.search(input).contains { $0.feature == "brunch" })
    }

    /// A weak effect below the bar of a hypothesis shows up on the watch list, and the watch list never repeats a
    /// factor and outcome that already is a hypothesis.
    func testTheWatchListHoldsWhatIsNotYetAPattern() {
        let input = history(count: 200, seed: 13, noiseFactors: 6, effects: [("late_meal", "charge", 1, -4, nil),
                                                                            ("alcohol", "charge", 1, -16, nil)])
        let all = HiddenPatterns.findingsAndWatchList(input)
        let watched = all.filter { $0.state == .watching }
        XCTAssertTrue(watched.allSatisfy { $0.forward.isEmpty && $0.foundDay == input.days.last })
        let keys = all.map { [$0.test.feature, $0.test.outcome, $0.test.condition ?? ""].joined(separator: "|") }
        XCTAssertEqual(keys.count, Set(keys).count, "one entry per factor, outcome and condition")
        XCTAssertTrue(all.contains { $0.test.feature == "alcohol" && $0.state != .watching })
        XCTAssertGreaterThanOrEqual(HiddenPatterns.search(input, q: HiddenPatterns.watchQ).count,
                                    HiddenPatterns.search(input).count, "the looser level never finds less")
    }

    func testTheSearchIsDeterministic() {
        let input = history(effects: [("alcohol", "charge", 1, -12, nil)], share: ["x": 0.2])
        XCTAssertEqual(HiddenPatterns.search(input), HiddenPatterns.search(input))
    }
}
