import XCTest
@testable import StrandAnalytics

/// Pins "three over six" (`CycleShiftRule`), the one rule every reader of a cycle's temperature rise uses
/// (decision 2026-12-10): synthetic biphasic cycles with deterministic noise, a flat series, a single hot night and
/// missing nights.
final class CycleShiftRuleTests: XCTestCase {

    /// A small deterministic generator (64-bit LCG), so the noise is the same on every run and platform.
    private struct Noise {
        var state: UInt64
        mutating func unit() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
        /// Bounded, roughly bell-shaped noise in ±`amplitude` (the mean of three uniforms).
        mutating func next(amplitude: Double) -> Double {
            ((unit() + unit() + unit()) / 3 * 2 - 1) * amplitude
        }
    }

    private func day(_ offset: Int, from origin: String = "2026-01-01") -> String {
        CyclePhaseEngine.shiftDay(origin, by: offset)!
    }

    /// How a synthetic night wobbles around its level.
    private enum Wobble {
        /// Independent bounded noise: three nights in a row can by chance each top the six before, which is the
        /// rule's own false-rise rate on noise (scale-free, since only the order of the nights counts).
        case random
        /// A night-to-night swing, a high night then a low one, plus bounded noise: a follicular stretch never holds
        /// three nights above its six, so the rise is the only thing the rule can find.
        case swinging
    }

    /// `cycles` cycles of `cycleLen` days after an 8-night lead-in, the luteal nights (from cycle day `riseDay`)
    /// lifted by `lift`. Returns the nights and each cycle's start with its true rise day.
    private func biphasic(cycles: Int, cycleLen: Int, riseDay: Int, lift: Double = 1.6, wobble: Wobble = .swinging,
                          seed: UInt64) -> (nights: [CyclePhaseEngine.FusedNight], cycles: [(start: String, rise: String)]) {
        var noise = Noise(state: seed)
        func jitter(_ i: Int) -> Double {
            switch wobble {
            case .random: return noise.next(amplitude: 0.75)
            case .swinging: return (i % 2 == 0 ? 0.3 : -0.3) + noise.next(amplitude: 0.2)
            }
        }
        var nights: [CyclePhaseEngine.FusedNight] = []
        var truth: [(String, String)] = []
        let leadIn = 8
        for i in 0..<leadIn { nights.append(.init(day: day(i), value: jitter(i))) }
        for c in 0..<cycles {
            let start = leadIn + c * cycleLen
            truth.append((day(start), day(start + riseDay - 1)))
            for d in 1...cycleLen {
                let i = start + d - 1
                nights.append(.init(day: day(i), value: (d >= riseDay ? lift : 0) + jitter(i)))
            }
        }
        return (nights, truth)
    }

    /// The found rise minus the true one, in days, for every cycle of a series (nil where none was found).
    private func offsets(cycleLen: Int, riseDay: Int, wobble: Wobble, seed: UInt64) -> [Int?] {
        let (nights, truth) = biphasic(cycles: 4, cycleLen: cycleLen, riseDay: riseDay, wobble: wobble, seed: seed)
        return truth.enumerated().map { i, cycle in
            let end = i + 1 < truth.count ? truth[i + 1].start : nil
            return CycleShiftRule.shiftDay(nights: nights, cycleStart: cycle.start, periodLength: 5, cycleEnd: end)
                .map { gap(cycle.rise, $0) }
        }
    }

    private static let lengthsAndRises = [(26, [11, 13, 16]), (28, [12, 15, 18]), (32, [14, 18, 21]), (35, [16, 20, 23])]

    private func gap(_ a: String, _ b: String) -> Int { CyclePhaseEngine.daysBetween(a, b)! }

    // MARK: - A known cycle is found within two days

    func testFindsTheRiseWithinTwoDaysAcrossLengthsAndRiseDays() {
        var checked = 0
        for (cycleLen, riseDays) in Self.lengthsAndRises {
            for riseDay in riseDays {
                let found = offsets(cycleLen: cycleLen, riseDay: riseDay, wobble: .swinging,
                                    seed: UInt64(cycleLen * 100 + riseDay))
                for (i, offset) in found.enumerated() {
                    guard let offset else {
                        XCTFail("no rise found: length \(cycleLen), rise day \(riseDay), cycle \(i)")
                        continue
                    }
                    XCTAssertLessThanOrEqual(abs(offset), 2, "length \(cycleLen), rise day \(riseDay), cycle \(i)")
                    checked += 1
                }
            }
        }
        XCTAssertEqual(checked, 48)
    }

    /// On independent noise the rule is sometimes early: three nights in a row can top their six by chance before
    /// the rise. The research run measured that at 4 to 7 % of cycles more than two days early (against 53 to 73 % for
    /// the first single warm night); here it must stay a small share, and the rule is never late.
    func testOnRandomNoiseTheRiseIsRarelyEarlyAndNeverLate() {
        var within = 0
        var total = 0
        for (cycleLen, riseDays) in Self.lengthsAndRises {
            for riseDay in riseDays {
                for offset in offsets(cycleLen: cycleLen, riseDay: riseDay, wobble: .random,
                                      seed: UInt64(cycleLen * 100 + riseDay)) {
                    total += 1
                    guard let offset else { continue }
                    XCTAssertLessThanOrEqual(offset, 2, "a rise found late")
                    if offset >= -2 { within += 1 }
                }
            }
        }
        XCTAssertEqual(total, 48)
        XCTAssertGreaterThanOrEqual(within, 42, "\(within) of \(total) cycles within two days")
    }

    func testTheCycleDayOfTheRunningCycleWaitsForTheThirdNight() {
        let (nights, truth) = biphasic(cycles: 2, cycleLen: 28, riseDay: 15, seed: 7)
        let current = truth[1]
        let rise = current.rise
        // Today is the second raised night: only two nights clear the bar, so there is no rise yet.
        XCTAssertNil(CycleShiftRule.shiftCycleDay(nights: nights, cycleStart: current.start, periodLength: 5,
                                                  today: day(1, from: rise)))
        // The third raised night confirms it, on the day it started.
        let confirmed = CycleShiftRule.shiftCycleDay(nights: nights, cycleStart: current.start, periodLength: 5,
                                                     today: day(2, from: rise))
        XCTAssertNotNil(confirmed)
        XCTAssertLessThanOrEqual(abs((confirmed ?? 0) - 15), 2)
    }

    // MARK: - No cycle, no rise

    func testAFlatSeriesWhoseNightsNeverHoldFindsNoRise() {
        // Nightly noise that never stays up: every other night is the low one, so no three nights in a row can clear
        // the six before them.
        var noise = Noise(state: 42)
        let nights = (0..<120).map { i in
            CyclePhaseEngine.FusedNight(day: day(i), value: (i % 2 == 0 ? 0.3 : -0.3) + noise.next(amplitude: 0.2))
        }
        for c in 0..<4 {
            XCTAssertNil(CycleShiftRule.shiftDay(nights: nights, cycleStart: day(c * 28 + 6), periodLength: 5,
                                                 cycleEnd: day((c + 1) * 28 + 6)))
        }
    }

    func testRandomNoiseRarelyMakesARise() {
        // The rule is not immune to noise (the research run found a rise in 17 of 69 cycles without one, against 68
        // of 69 for the old first-edge rule); on plain random nights it must stay the exception.
        var found = 0
        var cycles = 0
        for seed in UInt64(1)...UInt64(10) {
            var noise = Noise(state: seed)
            let nights = (0..<(8 + 4 * 28)).map { CyclePhaseEngine.FusedNight(day: day($0), value: noise.next(amplitude: 0.75)) }
            for c in 0..<4 {
                cycles += 1
                if CycleShiftRule.shiftDay(nights: nights, cycleStart: day(8 + c * 28), periodLength: 5,
                                           cycleEnd: day(8 + (c + 1) * 28)) != nil { found += 1 }
            }
        }
        XCTAssertEqual(cycles, 40)
        XCTAssertLessThanOrEqual(found, 12, "\(found) of \(cycles) noise-only cycles read a rise")
    }

    // MARK: - One hot night is not a rise

    func testASingleHotNightIsNotTheShift() {
        var noise = Noise(state: 9)
        let start = day(8)
        var nights = (0..<44).map { i -> CyclePhaseEngine.FusedNight in
            let cycleDay = i - 7                    // day(8) is cycle day 1
            let lifted = cycleDay >= 16 && cycleDay <= 28
            return .init(day: day(i), value: (lifted ? 1.6 : 0) + noise.next(amplitude: 0.75))
        }
        // Cycle day 9: one feverish night, far above anything else.
        nights[8 + 8] = .init(day: day(16), value: 4.0)
        let found = CycleShiftRule.shiftDay(nights: nights, cycleStart: start, periodLength: 5, cycleEnd: day(36))
        XCTAssertNotNil(found)
        XCTAssertNotEqual(found, day(16), "the hot night must not become the shift")
        XCTAssertLessThanOrEqual(abs(gap(day(8 + 15), found ?? start)), 2)

        // The same hot night in a cycle without a rise reads no rise at all.
        var flat = (0..<44).map { i in CyclePhaseEngine.FusedNight(day: day(i), value: i % 2 == 0 ? 0.2 : -0.2) }
        flat[16] = .init(day: day(16), value: 4.0)
        XCTAssertNil(CycleShiftRule.shiftDay(nights: flat, cycleStart: start, periodLength: 5, cycleEnd: day(36)))
    }

    func testARiseInsideThePeriodIsNotTheShift() {
        // Warm nights on cycle days 2 to 4 (the period runs five days), then the real rise on day 15.
        let nights = (0..<40).map { i -> CyclePhaseEngine.FusedNight in
            let cycleDay = i - 7
            let warm = (2...4).contains(cycleDay) || cycleDay >= 15
            return .init(day: day(i), value: warm ? 1.5 : (i % 2 == 0 ? 0.1 : -0.1))
        }
        XCTAssertEqual(CycleShiftRule.shiftDay(nights: nights, cycleStart: day(8), periodLength: 5), day(8 + 14))
    }

    func testANightOnlyEqualToTheBarDoesNotClearIt() {
        let base: [Double?] = [0, 0, 0, 0, 0, 1]
        XCTAssertNil(CycleShiftRule.shiftIndex(fused: base + [1, 2, 2], from: 6))
        XCTAssertEqual(CycleShiftRule.shiftIndex(fused: base + [1.01, 2, 2], from: 6), 6)
    }

    // MARK: - Missing nights

    func testMissingNights() {
        // Too few of the six nights before (three of six): that candidate does not count.
        let sparse: [Double?] = [0, nil, 0, nil, 0, nil, 2, 2, 2]
        XCTAssertNil(CycleShiftRule.shiftIndex(fused: sparse, from: 6))
        // Four of six are enough.
        let enough: [Double?] = [0, nil, 0, 0, 0, nil, 2, 2, 2]
        XCTAssertEqual(CycleShiftRule.shiftIndex(fused: enough, from: 6), 6)
        // A missing night among the three is skipped: the rise still starts where it started, confirmed by the next
        // night that holds a reading. Counting it as a failed night would hide the whole rise, since every later
        // candidate's six would hold the raised nights.
        let gapInRise: [Double?] = [0, 0, 0, 0, 0, 0, 2, nil, 2, 2, 2]
        XCTAssertEqual(CycleShiftRule.shiftIndex(fused: gapInRise, from: 6), 6)
        // The shift night itself must hold a reading, and the three must lie within five nights.
        XCTAssertEqual(CycleShiftRule.shiftIndex(fused: [0, 0, 0, 0, 0, 0, nil, 2, 2, 2], from: 6), 7)
        XCTAssertNil(CycleShiftRule.shiftIndex(fused: [0, 0, 0, 0, 0, 0, 2, nil, nil, nil, 2, 2], from: 6, before: 7 + 4))
        // Only two nights so far: no rise yet.
        XCTAssertNil(CycleShiftRule.shiftIndex(fused: [0, 0, 0, 0, 0, 0, 2, 2], from: 6))

        // Day-keyed: nights simply absent from the series are placed on the calendar, so a missing follicular stretch
        // does not move the rise.
        let (all, truth) = biphasic(cycles: 2, cycleLen: 28, riseDay: 15, seed: 3)
        let dropped = Set([day(10), day(13), day(19), day(20), day(38), day(41)])
        let nights = all.filter { !dropped.contains($0.day) }
        for (i, cycle) in truth.enumerated() {
            let end = i + 1 < truth.count ? truth[i + 1].start : nil
            let found = CycleShiftRule.shiftDay(nights: nights, cycleStart: cycle.start, periodLength: 5, cycleEnd: end)
            XCTAssertLessThanOrEqual(abs(gap(cycle.rise, found ?? cycle.start)), 2, "cycle \(i)")
        }
        // No nights at all: no rise, never a guess.
        XCTAssertNil(CycleShiftRule.shiftDay(nights: [], cycleStart: day(0), periodLength: 5))
    }

    func testTheRiseStaysInsideItsCycle() {
        // A rise that would need the next cycle's nights to be confirmed belongs to neither cycle.
        let nights = (0..<40).map { i -> CyclePhaseEngine.FusedNight in
            .init(day: day(i), value: i >= 32 ? 2 : (i % 2 == 0 ? 0.1 : -0.1))
        }
        XCTAssertNil(CycleShiftRule.shiftDay(nights: nights, cycleStart: day(8), periodLength: 5, cycleEnd: day(34)))
        XCTAssertEqual(CycleShiftRule.shiftDay(nights: nights, cycleStart: day(8), periodLength: 5, cycleEnd: day(35)),
                       day(32))
    }
}
