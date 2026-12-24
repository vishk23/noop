import XCTest
@testable import StrandCore
import WhoopStore

/// Pins `StressMath.proxyRows(days:)` (#R-stress-chart) — the daily 0-3 stress-proxy
/// persistence that lets `plot_metric` chart "stress" for the first time. Must match `StressMath`'s own
/// formula exactly (same z-score + squash `StressView` uses live), since a chart and the Stress screen
/// must never disagree — including `StressModel`'s own rule that a day with no baseline behind it (no
/// prior days carrying RHR/HRV) gets no score at all, never a fabricated neutral value.
final class StressMathTests: XCTestCase {

    private func day(_ dayStr: String, restingHr: Int? = nil, avgHrv: Double? = nil) -> DailyMetric {
        DailyMetric(day: dayStr, totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil,
                    lightMin: nil, disturbances: nil, restingHr: restingHr, avgHrv: avgHrv,
                    recovery: nil, strain: nil, exerciseCount: nil)
    }

    func testFirstDayHasNoBaselineSoNoRowIsProduced() {
        // Matches `StressModel.init`'s own rule: with zero prior days, `meanRHR`/`meanHRV` are nil, so
        // `derivedAvailable` is false and the day gets no score — never a fabricated neutral value.
        let rows = StressMath.proxyRows(days: [day("2026-01-01", restingHr: 55, avgHrv: 60)], cut: .none)
        XCTAssertTrue(rows.isEmpty)
    }

    func testADayWithNoRHROrHRVIsSkippedEvenWithAnEstablishedBaseline() {
        var days = (1...5).map { day("2026-01-0\($0)", restingHr: 50, avgHrv: 70) }
        days.append(day("2026-01-06"))   // no signal at all
        let rows = StressMath.proxyRows(days: days, cut: .none)
        XCTAssertFalse(rows.contains { $0.day == "2026-01-06" })
    }

    func testMatchesStressMathDirectlyOverARollingBaseline() {
        // 5 baseline days with a touch of natural variance (a constant baseline has zero std deviation,
        // which zeroes both z-score terms outright — real nights always vary a little), then one day with
        // RHR up / HRV down — should read stressed (> 1.5), matching a hand-computed StressMath call over
        // the exact same baseline window.
        let baselineRHR = [49, 50, 51, 50, 50]
        let baselineHRV: [Double] = [68, 70, 72, 70, 69]
        var days = zip(1...5, zip(baselineRHR, baselineHRV)).map { i, rh in
            day("2026-01-0\(i)", restingHr: rh.0, avgHrv: rh.1)
        }
        days.append(day("2026-01-06", restingHr: 62, avgHrv: 50))

        let rows = StressMath.proxyRows(days: days, cut: .none)
        guard let today = rows.first(where: { $0.day == "2026-01-06" }) else {
            return XCTFail("expected a stress row for the scored day")
        }

        let baseline = Array(days[0..<5])
        let rhrBase = baseline.compactMap { $0.restingHr }.map(Double.init)
        let hrvBase = baseline.compactMap { $0.avgHrv }
        let meanRHR = StressMath.mean(rhrBase)
        let sdRHR = StressMath.std(rhrBase, mean: meanRHR)
        let meanHRV = StressMath.mean(hrvBase)
        let sdHRV = StressMath.std(hrvBase, mean: meanHRV)
        let expectedRaw = StressMath.rawScore(rhrToday: 62, meanRHR: meanRHR, sdRHR: sdRHR,
                                              hrvToday: 50, meanHRV: meanHRV, sdHRV: sdHRV)
        // Five paired nights are under `minPairNights`, so the two terms are taken as independent and
        // the sum is divided by sqrt 2.
        let expected = StressMath.squash(expectedRaw / 2.0.squareRoot())

        XCTAssertEqual(today.value, expected, accuracy: 0.0001)
        XCTAssertGreaterThan(today.value, 1.5, "an RHR-up/HRV-down day should read more stressed than baseline")
    }

    /// Thirty nights where resting HR and HRV move together (ρ near 1), then probe days.
    private func coupledWindow() -> [DailyMetric] {
        (1...30).map { i in
            let wobble = Double((i * 7) % 11) - 5                       // -5 … 5
            return day(String(format: "2026-03-%02d", i), restingHr: 50 + Int(wobble),
                       avgHrv: 70 - wobble * 2 + Double(i % 2))
        }
    }

    func testCoupledSignalsAreNotCountedTwice() throws {
        let window = coupledWindow()
        let reference = StressMath.reference(before: window.count, in: window + [day("2026-04-01")], cut: .none)
        XCTAssertGreaterThan(reference.pairScale, 1.9, "strongly coupled nights → scale near 2")
        XCTAssertLessThanOrEqual(reference.pairScale, 2.0)
        // The same RHR-up / HRV-down shift reads lower than the plain double-counting sum would.
        let plain = StressMath.squash(StressMath.rawScore(
            rhrToday: 55, meanRHR: reference.meanRHR, sdRHR: reference.sdRHR,
            hrvToday: 60, meanHRV: reference.meanHRV, sdHRV: reference.sdHRV))
        let level = try XCTUnwrap(StressMath.level(rhrToday: 55, hrvToday: 60, reference: reference))
        XCTAssertLessThan(level, plain)
        XCTAssertGreaterThan(level, 1.5)
    }

    func testOneSignalAloneIsNotDivided() throws {
        let window = coupledWindow()
        let reference = StressMath.reference(before: window.count, in: window + [day("2026-04-01")], cut: .none)
        let onlyRHR = try XCTUnwrap(StressMath.level(rhrToday: 55, hrvToday: nil, reference: reference))
        XCTAssertEqual(onlyRHR, StressMath.squash((55 - reference.meanRHR!) / reference.sdRHR), accuracy: 1e-12)
    }

    func testThePairScaleKeepsTheOrderOfDays() {
        // Tracks a varying input: probe days further from the baseline still read higher, and the
        // order of a whole stored series is the order the plain sum gave.
        var days = coupledWindow()
        for (i, (rhr, hrv)) in [(48, 78.0), (50, 70.0), (53, 64.0), (56, 58.0), (60, 50.0)].enumerated() {
            days.append(day(String(format: "2026-04-%02d", i + 1), restingHr: rhr, avgHrv: hrv))
        }
        let rows = StressMath.proxyRows(days: days, cut: .none)
        let probes = rows.filter { $0.day.hasPrefix("2026-04") }.map(\.value)
        XCTAssertEqual(probes.count, 5)
        for i in 1..<probes.count { XCTAssertGreaterThan(probes[i], probes[i - 1]) }
        XCTAssertLessThan(probes[0], 1.0)
        XCTAssertGreaterThan(probes[4], 2.0)
    }

    func testPairCorrelationNeedsEnoughNightsAndIsClamped() {
        XCTAssertEqual(StressMath.pairCorrelation([(1, 1), (2, 2), (3, 3)]), 0, "too few nights")
        let opposed = (0..<10).map { (Double($0), -Double($0)) }
        XCTAssertEqual(StressMath.pairCorrelation(opposed), 0, "a negative estimate is clamped to 0")
        let together = (0..<10).map { (Double($0), Double($0) * 2) }
        XCTAssertEqual(StressMath.pairCorrelation(together), 1, accuracy: 1e-12)
    }

    func testEveryRowStaysWithinTheZeroToThreeRange() {
        var days = (1...5).map { day("2026-02-0\($0)", restingHr: 48, avgHrv: 90) }
        days.append(day("2026-02-06", restingHr: 90, avgHrv: 20))   // an extreme outlier day
        let rows = StressMath.proxyRows(days: days, cut: .none)
        XCTAssertFalse(rows.isEmpty)
        for row in rows {
            XCTAssertGreaterThanOrEqual(row.value, 0)
            XCTAssertLessThanOrEqual(row.value, 3)
        }
    }

    func testEachRowIsKeyedStress() {
        var days = (1...5).map { day("2026-03-0\($0)", restingHr: 50, avgHrv: 70) }
        days.append(day("2026-03-06", restingHr: 55, avgHrv: 65))
        let rows = StressMath.proxyRows(days: days, cut: .none)
        XCTAssertTrue(rows.allSatisfy { $0.key == "stress" })
    }

    // MARK: - Recalibration (AI-28)

    /// 20 nights at an old HRV level of 90 ms, a recalibration, then nights around 78 ms: the reported
    /// case, where a night of 82 ms was read as "HRV is down".
    private var recalibratedDays: [DailyMetric] {
        let old = (1...20).map { day(String(format: "2026-09-%02d", $0), restingHr: 50, avgHrv: 90 + Double($0 % 3)) }
        let new = (1...6).map { day(String(format: "2026-10-%02d", $0), restingHr: 50,
                                    avgHrv: [77, 79, 78, 76, 80, 78][$0 - 1]) }
        return old + new + [day("2026-10-07", restingHr: 50, avgHrv: 82)]
    }

    private let cut = StressMath.Cut(hrvFirstNight: "2026-10-01", rhrFirstNight: "2026-10-01")

    func testADayBeforeTheRecalibrationKeepsItsOwnPast() {
        let days = recalibratedDays
        let index = days.firstIndex { $0.day == "2026-09-20" }!
        XCTAssertEqual(StressMath.reference(before: index, in: days, cut: cut),
                       StressMath.reference(before: index, in: days, cut: .none))
    }

    func testTheRepairReplacesOnlyNoopsOwnStaleRows() {
        let days = recalibratedDays
        let legacy = Dictionary(StressMath.proxyRows(days: days, cut: .none).map { ($0.day, $0.value) },
                                uniquingKeysWith: { _, b in b })
        var existing = legacy
        existing["2026-10-03"] = 0.4   // an imported WHOOP value
        let repair = StressMath.proxyRepairs(days: days, cut: cut, existing: existing,
                                             importedDays: ["2026-10-03"])
        let fixed = Dictionary(repair.upserts.map { ($0.day, $0.value) }, uniquingKeysWith: { _, b in b })
        let fresh = Dictionary(StressMath.proxyRows(days: days, cut: cut).map { ($0.day, $0.value) },
                               uniquingKeysWith: { _, b in b })
        XCTAssertEqual(fixed["2026-10-07"] ?? -1, fresh["2026-10-07"] ?? -2, accuracy: 1e-9)
        XCTAssertNil(fixed["2026-10-03"], "an imported row is never replaced")
        XCTAssertFalse(repair.upserts.contains { $0.day < "2026-10-01" }, "days before the cut are untouched")
        // The first counted night has no counted night before it, so its stale row goes instead of staying.
        XCTAssertEqual(repair.deletions, ["2026-10-01"])
        // Applying the repair leaves nothing more to do.
        var applied = existing
        for row in repair.upserts { applied[row.day] = row.value }
        for gone in repair.deletions { applied[gone] = nil }
        let again = StressMath.proxyRepairs(days: days, cut: cut, existing: applied,
                                            importedDays: ["2026-10-03"])
        XCTAssertTrue(again.upserts.isEmpty)
        XCTAssertTrue(again.deletions.isEmpty)
    }

    func testTheRepairNeedsHistoryReachingTheCut() {
        let days = recalibratedDays.filter { $0.day >= "2026-10-02" }
        let repair = StressMath.proxyRepairs(days: days, cut: cut, existing: [:], importedDays: [])
        XCTAssertTrue(repair.upserts.isEmpty)
        XCTAssertTrue(repair.deletions.isEmpty)
        XCTAssertTrue(StressMath.proxyRepairs(days: recalibratedDays, cut: .none,
                                              existing: [:], importedDays: []).upserts.isEmpty)
    }

    /// The rebuild reads every one of NOOP's own days again against its full history: a row written from a
    /// shorter window is replaced, a row the rule cannot score goes, an imported value stays.
    func testTheRebuildRereadsEveryOwnDayAndKeepsImportedOnes() {
        let days = recalibratedDays
        let fresh = Dictionary(StressMath.proxyRows(days: days, cut: cut).map { ($0.day, $0.value) },
                               uniquingKeysWith: { _, b in b })
        var existing = Dictionary(
            StressMath.proxyRows(days: Array(days.suffix(10)), cut: cut).map { ($0.day, $0.value) },
            uniquingKeysWith: { _, b in b })   // written by passes that saw only the last ten days
        existing["2026-10-03"] = 0.4          // an imported WHOOP value
        existing[days[0].day] = 1.0           // the first day has no history, so no reading
        let rebuild = StressMath.proxyRebuild(days: days, cut: cut, existing: existing,
                                              importedDays: ["2026-10-03"])
        var applied = existing
        for row in rebuild.upserts { applied[row.day] = row.value }
        for gone in rebuild.deletions { applied[gone] = nil }
        for (day, value) in fresh where day != "2026-10-03" {
            XCTAssertEqual(applied[day] ?? -1, value, accuracy: 1e-9, day)
        }
        XCTAssertEqual(applied["2026-10-03"], 0.4, "an imported row is never replaced")
        XCTAssertNil(applied[days[0].day])
        XCTAssertTrue(rebuild.deletions.contains(days[0].day))
        // A second rebuild over the result has nothing left to do.
        let again = StressMath.proxyRebuild(days: days, cut: cut, existing: applied, importedDays: ["2026-10-03"])
        XCTAssertTrue(again.upserts.isEmpty)
        XCTAssertTrue(again.deletions.isEmpty)
    }
}

/// The Stress screen's reading of the newest scorable day (`StressMath.daily`), the one Android takes through
/// the core (`stress.daily`) so both phones show the same number for a day without a stored row.
final class StressDailyReadingTests: XCTestCase {

    private func day(_ dayStr: String, restingHr: Int? = nil, avgHrv: Double? = nil) -> DailyMetric {
        DailyMetric(day: dayStr, totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil,
                    lightMin: nil, disturbances: nil, restingHr: restingHr, avgHrv: avgHrv,
                    recovery: nil, strain: nil, exerciseCount: nil)
    }

    /// Thirty coupled nights (resting HR up when HRV is down), so the pair correlation is near 1.
    private func coupled() -> [DailyMetric] {
        (1...30).map { i in
            let wobble = Double((i * 7) % 11) - 5
            return day(String(format: "2026-03-%02d", i), restingHr: 50 + Int(wobble),
                       avgHrv: 70 - wobble * 2 + Double(i % 2))
        }
    }

    func testADayWithoutAStoredRowReadsTheOneDailyFormulaNotThePlainSum() throws {
        let days = coupled() + [day("2026-04-01", restingHr: 58, avgHrv: 55)]
        let reading = try XCTUnwrap(StressMath.daily(days: days, stored: [:], cut: .none))
        let reference = StressMath.reference(before: 30, in: days, cut: .none)
        XCTAssertEqual(reading.day, "2026-04-01")
        XCTAssertFalse(reading.usingStored)
        XCTAssertEqual(reading.score, try XCTUnwrap(StressMath.level(rhrToday: 58, hrvToday: 55, reference: reference)),
                       accuracy: 1e-12)
        let plain = StressMath.squash(StressMath.rawScore(rhrToday: 58, meanRHR: reference.meanRHR,
                                                          sdRHR: reference.sdRHR, hrvToday: 55,
                                                          meanHRV: reference.meanHRV, sdHRV: reference.sdHRV))
        XCTAssertLessThan(reading.score, plain - 0.05, "the coupled pair is no longer counted twice")
        XCTAssertEqual(try XCTUnwrap(reading.rhrDelta), 58 - reference.meanRHR!, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(reading.hrvDelta), 55 - reference.meanHRV!, accuracy: 1e-12)
        XCTAssertEqual(reading.rhrToday, 58)
        XCTAssertEqual(reading.hrvToday, 55)
    }

    func testTheRecalibrationCutLeavesTheNightsBeforeItOut() throws {
        // A reset on 2026-03-20: the window must read only the nights from then on, as Apple's screen does.
        let days = coupled() + [day("2026-04-01", restingHr: 58, avgHrv: 55)]
        let cut = StressMath.Cut(hrvFirstNight: "2026-03-20", rhrFirstNight: "2026-03-20")
        let reading = try XCTUnwrap(StressMath.daily(days: days, stored: [:], cut: cut))
        let reference = StressMath.reference(before: 30, in: days, cut: cut)
        XCTAssertEqual(reading.score, try XCTUnwrap(StressMath.level(rhrToday: 58, hrvToday: 55, reference: reference)),
                       accuracy: 1e-12)
        let uncut = try XCTUnwrap(StressMath.daily(days: days, stored: [:], cut: .none))
        XCTAssertNotEqual(reading.score, uncut.score, accuracy: 1e-6)
    }

    func testAVitalsLessTodayCarriesTheNewestScorableDay() throws {
        let days = coupled() + [day("2026-04-01", restingHr: 58, avgHrv: 55), day("2026-04-02")]
        let reading = try XCTUnwrap(StressMath.daily(days: days, stored: [:], cut: .none))
        XCTAssertEqual(reading.day, "2026-04-01")
    }

    func testAStoredRowWinsClampedAndTheTrendKeepsStoredDays() throws {
        let days = coupled() + [day("2026-04-01")]
        let reading = try XCTUnwrap(StressMath.daily(days: days, stored: ["2026-04-01": 3.4, "2026-03-05": 0.2],
                                                     cut: .none))
        XCTAssertEqual(reading.day, "2026-04-01")
        XCTAssertTrue(reading.usingStored)
        XCTAssertEqual(reading.score, 3)
        XCTAssertEqual(reading.trend.first { $0.day == "2026-03-05" }?.value, 0.2)
        XCTAssertEqual(reading.trend.last?.day, "2026-04-01")
        XCTAssertEqual(reading.trend.last?.value, 3)
    }

    func testTheTrendReadsEveryOtherDayAgainstTheScoredDaysWindow() throws {
        let days = coupled() + [day("2026-04-01", restingHr: 58, avgHrv: 55)]
        let reading = try XCTUnwrap(StressMath.daily(days: days, stored: [:], cut: .none))
        let reference = StressMath.reference(before: 30, in: days, cut: .none)
        XCTAssertEqual(reading.trend.count, days.count)
        for (point, d) in zip(reading.trend, days) {
            XCTAssertEqual(point.day, d.day)
            XCTAssertEqual(point.value, StressMath.level(rhrToday: d.restingHr.map(Double.init), hrvToday: d.avgHrv,
                                                         reference: reference)!, accuracy: 1e-12)
        }
    }

    func testNoSignalAnywhereIsNoReading() {
        XCTAssertNil(StressMath.daily(days: (1...5).map { day("2026-07-0\($0)") }, stored: [:], cut: .none))
        XCTAssertNil(StressMath.daily(days: [], stored: [:], cut: .none))
        // One night alone has no window behind it.
        XCTAssertNil(StressMath.daily(days: [day("2026-07-01", restingHr: 55, avgHrv: 60)], stored: [:], cut: .none))
    }
}
