import XCTest
import WhoopStore
@testable import StrandAnalytics

/// Pins the shared illness reading and its cycle context (phase 3, Q70): the wearer's own second-half rise is taken
/// off only with two earlier cycles, inside the expected cycle, under the offset plus a margin, and never while HRV
/// or respiration fire as well.
final class IllnessSignalReadingTests: XCTestCase {

    private func day(_ i: Int, rhr: Int, hrv: Double, temp: Double, resp: Double = 14) -> DailyMetric {
        DailyMetric(day: CyclePhaseEngine.shiftDay("2026-01-01", by: i)!, totalSleepMin: 420, efficiency: 0.9,
                    deepMin: 80, remMin: 90, lightMin: 250, disturbances: 1, restingHr: rhr, avgHrv: hrv,
                    recovery: 60, strain: 10, exerciseCount: nil, skinTempDevC: temp, respRateBpm: resp)
    }

    /// 40 calm nights with a little spread, then two nights where temperature and resting HR rise.
    private func history(rise rhrUp: Int, tempUp: Double, hrvDrop: Double = 0, respUp: Double = 0) -> [DailyMetric] {
        var days: [DailyMetric] = []
        for i in 0..<40 {
            let rhr: Int = 54 + i % 3
            let hrv: Double = 58 + Double(i % 5)
            let temp: Double = Double(i % 3 - 1) * 0.05
            let resp: Double = 14 + Double(i % 3) * 0.2
            days.append(day(i, rhr: rhr, hrv: hrv, temp: temp, resp: resp))
        }
        for i in 40..<42 {
            days.append(day(i, rhr: 55 + rhrUp, hrv: 60 - hrvDrop, temp: tempUp, resp: 14 + respUp))
        }
        return days
    }

    private let offset = IllnessSignalReading.LutealOffset(skinTempC: 0.8, restingHR: 7, cycles: 3)
    private func luteal(day: Int? = 22, length: Int? = 28, offset o: IllnessSignalReading.LutealOffset? = nil) -> IllnessSignalReading.CycleState {
        .init(inSecondHalf: true, cycleDay: day, expectedLength: length, offset: o ?? offset)
    }

    func testWithoutCycleContextTheSignalsAreReadAsTheyAre() {
        let out = IllnessSignalReading.evaluate(history(rise: 8, tempUp: 0.9), context: .init())
        XCTAssertNotNil(out)
        XCTAssertFalse(out!.cycleAdjusted)
        XCTAssertNotEqual(out!.result.level, .quiet)
        XCTAssertEqual(out!.prepared.deltas.restingHRUp.map { $0 >= 7 }, true)
    }

    func testTheWearersOwnRiseIsTakenOffInTheSecondHalf() {
        let days = history(rise: 8, tempUp: 0.9)
        let raw = IllnessSignalReading.evaluate(days, context: .init())!
        let adjusted = IllnessSignalReading.evaluate(days, context: .init(), cycle: luteal())!
        XCTAssertTrue(adjusted.cycleAdjusted)
        XCTAssertLessThan(IllnessSignalReading.rank(adjusted.result.level), IllnessSignalReading.rank(raw.result.level))
    }

    func testNeverWithoutTwoEarlierCycles() {
        let few = IllnessSignalReading.LutealOffset(skinTempC: 0.8, restingHR: 7, cycles: 1)
        XCTAssertFalse(IllnessSignalReading.evaluate(history(rise: 8, tempUp: 0.9), context: .init(),
                                                     cycle: luteal(offset: few))!.cycleAdjusted)
        XCTAssertFalse(IllnessSignalReading.evaluate(history(rise: 8, tempUp: 0.9), context: .init(),
                                                     cycle: .init(inSecondHalf: true, cycleDay: 22, expectedLength: 28,
                                                                  offset: nil))!.cycleAdjusted)
    }

    func testNeverPastTheExpectedPeriodOrOutsideTheSecondHalf() {
        let days = history(rise: 8, tempUp: 0.9)
        XCTAssertFalse(IllnessSignalReading.evaluate(days, context: .init(), cycle: luteal(day: 33))!.cycleAdjusted)
        var follicular = luteal(); follicular.inSecondHalf = false
        XCTAssertFalse(IllnessSignalReading.evaluate(days, context: .init(), cycle: follicular)!.cycleAdjusted)
    }

    func testNeverAboveTheOwnOffsetPlusAMargin() {
        XCTAssertFalse(IllnessSignalReading.evaluate(history(rise: 14, tempUp: 0.9), context: .init(),
                                                     cycle: luteal())!.cycleAdjusted)
        XCTAssertFalse(IllnessSignalReading.evaluate(history(rise: 8, tempUp: 1.4), context: .init(),
                                                     cycle: luteal())!.cycleAdjusted)
    }

    func testNeverWhenHRVOrRespirationFireToo() {
        XCTAssertFalse(IllnessSignalReading.evaluate(history(rise: 8, tempUp: 0.9, hrvDrop: 25), context: .init(),
                                                     cycle: luteal())!.cycleAdjusted)
        XCTAssertFalse(IllnessSignalReading.evaluate(history(rise: 8, tempUp: 0.9, respUp: 4), context: .init(),
                                                     cycle: luteal())!.cycleAdjusted)
    }

    func testTheOffsetIsLearnedFromCompletedCycles() {
        // Three 28-day cycles: follicular nights at 0 °C and 55 bpm, luteal nights at +0.4 °C and 58 bpm.
        var days: [DailyMetric] = []
        var cycles: [CycleTrainingPattern.Cycle] = []
        for c in 0..<4 {
            let start = CyclePhaseEngine.shiftDay("2026-01-01", by: c * 28)!
            cycles.append(.init(start: start, shift: CyclePhaseEngine.shiftDay(start, by: 14), periodDays: 5))
            for d in 0..<28 {
                let luteal = d >= 16
                days.append(day(c * 28 + d, rhr: luteal ? 58 : 55, hrv: 60, temp: luteal ? 0.4 : 0))
            }
        }
        let o = IllnessSignalReading.lutealOffset(days: days, cycles: cycles)
        XCTAssertEqual(o?.cycles, 3)
        XCTAssertEqual(o?.skinTempC ?? 0, 0.4, accuracy: 0.001)
        XCTAssertEqual(o?.restingHR ?? 0, 3, accuracy: 0.001)
        XCTAssertNil(IllnessSignalReading.lutealOffset(days: days, cycles: Array(cycles.prefix(2))))
    }
    // MARK: - Review finding M5

    func testNeverWithoutALoggedCycleStart() {
        // The nights alone say "second half", but no start is logged: nothing is downgraded.
        XCTAssertFalse(IllnessSignalReading.evaluate(history(rise: 8, tempUp: 0.9), context: .init(),
                                                     cycle: luteal(day: nil))!.cycleAdjusted)
    }

    /// Half of the baseline month lay in a second half, so the baseline already holds half of the wearer's rise.
    private func halfLutealBaseline(_ days: [DailyMetric], offset o: IllnessSignalReading.LutealOffset) -> IllnessSignalReading.CycleState {
        let base = days.suffix(31).dropLast(3).map(\.day)
        return .init(inSecondHalf: true, cycleDay: 22, expectedLength: 28, offset: o,
                     lutealDays: Set(base.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)))
    }

    func testAPlainSecondHalfRiseIsStillDowngraded() {
        let own = IllnessSignalReading.LutealOffset(skinTempC: 1.4, restingHR: 12, cycles: 3)
        // Above the mixed baseline by about half the wearer's own rise.
        let days = history(rise: 6, tempUp: 0.85)
        let raw = IllnessSignalReading.evaluate(days, context: .init())!
        XCTAssertNotEqual(raw.result.level, .quiet)
        let adjusted = IllnessSignalReading.evaluate(days, context: .init(), cycle: halfLutealBaseline(days, offset: own))!
        XCTAssertTrue(adjusted.cycleAdjusted)
        XCTAssertLessThan(IllnessSignalReading.rank(adjusted.result.level), IllnessSignalReading.rank(raw.result.level))
    }

    func testAnInfectionOnTopOfASecondHalfRiseIsNotMasked() {
        let own = IllnessSignalReading.LutealOffset(skinTempC: 1.4, restingHR: 12, cycles: 3)
        // The cycle's share plus an infection: within the whole offset plus its margin, which the old rule took
        // off in full, but well above the part the mixed baseline does not already hold.
        let days = history(rise: 10, tempUp: 1.2)
        let raw = IllnessSignalReading.evaluate(days, context: .init())!
        XCTAssertNotEqual(raw.result.level, .quiet)
        let read = IllnessSignalReading.evaluate(days, context: .init(), cycle: halfLutealBaseline(days, offset: own))!
        XCTAssertFalse(read.cycleAdjusted)
        XCTAssertEqual(read.result.level, raw.result.level)
    }

    func testTheSecondHalfDaysRunFromTheRiseToTheNextStart() {
        let cycles = [CycleTrainingPattern.Cycle(start: "2026-01-01", shift: "2026-01-15"),
                      CycleTrainingPattern.Cycle(start: "2026-01-29", shift: nil),
                      CycleTrainingPattern.Cycle(start: "2026-02-26", shift: "2026-03-12")]
        let days = IllnessSignalReading.lutealDays(cycles: cycles, today: "2026-03-16")
        XCTAssertTrue(days.contains("2026-01-17"))
        XCTAssertTrue(days.contains("2026-01-28"))
        XCTAssertFalse(days.contains("2026-01-29"))
        XCTAssertFalse(days.contains("2026-02-10"))
        XCTAssertEqual(days.filter { $0 >= "2026-03-01" }.sorted(), ["2026-03-14", "2026-03-15", "2026-03-16"])
    }

    // MARK: - Absolute skin temperature (hardening, 2026-12-08)

    /// `skinTempDevC` is bimodal: Apple imports may write an ABSOLUTE wrist °C there (`DailyMetric.skinTempC`'s
    /// doc), and `VitalBands.isAbsoluteSkinTemp` separates the two by magnitude. Read as a deviation, 33.4 °C
    /// would be z ≈ 110 and fire the temperature signal on every such night.
    private func withSkin(_ days: [DailyMetric], last values: [Double?]) -> [DailyMetric] {
        var out = days
        for (k, v) in values.enumerated() {
            let i = out.count - values.count + k
            let d = out[i]
            out[i] = DailyMetric(day: d.day, totalSleepMin: d.totalSleepMin, efficiency: d.efficiency, deepMin: d.deepMin,
                                 remMin: d.remMin, lightMin: d.lightMin, disturbances: d.disturbances,
                                 restingHr: d.restingHr, avgHrv: d.avgHrv, recovery: d.recovery, strain: d.strain,
                                 exerciseCount: d.exerciseCount, skinTempDevC: v, respRateBpm: d.respRateBpm)
        }
        return out
    }

    func testAnAbsoluteSkinTemperatureIsNotReadAsADeviation() {
        let days = withSkin(history(rise: 0, tempUp: 0), last: [33.4, 33.6])
        let prepared = IllnessSignalReading.prepare(days)
        XCTAssertNotNil(prepared)
        XCTAssertNil(prepared?.inputs.skinTemp, "an absolute °C is no deviation; the signal stays absent")
        XCTAssertNil(prepared?.distanceFeatures.skinTemp)
        XCTAssertNil(prepared?.deltas.skinTempUp)
        let out = IllnessSignalReading.evaluate(days, context: .init())
        XCTAssertEqual(out?.result.level, .quiet)
    }

    func testAnAbsoluteNewestNightLeavesNoDeviationToRead() {
        // The newest night is what the signal must clear; an absolute there leaves nothing to read, and the
        // deviation the night before does not stand in for it.
        let prepared = IllnessSignalReading.prepare(withSkin(history(rise: 0, tempUp: 0), last: [0.9, 33.6]))
        XCTAssertNil(prepared?.inputs.skinTemp)
        XCTAssertNil(prepared?.deltas.skinTempUp)
    }

    func testAnAbsoluteNightBeforeDoesNotDiluteTheNewestDeviation() {
        let prepared = IllnessSignalReading.prepare(withSkin(history(rise: 0, tempUp: 0), last: [33.4, 0.9]))
        XCTAssertEqual(prepared?.inputs.skinTemp?.zIllnessward ?? 0, 0.9 / 0.3, accuracy: 1e-9)
        XCTAssertEqual(prepared?.deltas.skinTempUp ?? 0, 0.9, accuracy: 1e-9)
    }

    func testADeviationStillCounts() {
        let prepared = IllnessSignalReading.prepare(history(rise: 0, tempUp: 0.9))
        XCTAssertEqual(prepared?.inputs.skinTemp?.zIllnessward ?? 0, 0.9 / 0.3, accuracy: 1e-9)
        XCTAssertEqual(prepared?.deltas.skinTempUp ?? 0, 0.9, accuracy: 1e-9)
    }

    func testTheOwnRiseIsLearnedFromDeviationsOnly() {
        // The same three cycles as above, with one absolute night in each luteal half: the rise stays 0.4 °C.
        var days: [DailyMetric] = []
        var cycles: [CycleTrainingPattern.Cycle] = []
        for c in 0..<4 {
            let start = CyclePhaseEngine.shiftDay("2026-01-01", by: c * 28)!
            cycles.append(.init(start: start, shift: CyclePhaseEngine.shiftDay(start, by: 14), periodDays: 5))
            for d in 0..<28 {
                let luteal = d >= 16
                days.append(day(c * 28 + d, rhr: luteal ? 58 : 55, hrv: 60, temp: d == 20 ? 33.5 : (luteal ? 0.4 : 0)))
            }
        }
        let o = IllnessSignalReading.lutealOffset(days: days, cycles: cycles)
        XCTAssertEqual(o?.skinTempC ?? 0, 0.4, accuracy: 0.001)
    }
}
