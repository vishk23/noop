import XCTest
@testable import StrandAnalytics

final class CyclePhaseEngineTests: XCTestCase {

    /// Build a synthetic biphasic series of `cycles` repeats of a `cycleLen`-day cycle, oldest→newest.
    /// Follicular nights sit near 0; luteal nights (the back `lutealLen` days of each cycle) are elevated.
    /// tempZ leads, rhrZ ↑ and hrvZ ↓ corroborate (note hrvZ is the RAW HRV z, which the engine negates).
    private func biphasic(cycles: Int, cycleLen: Int = 28, lutealLen: Int = 12,
                          start: String = "2026-01-01") -> [CyclePhaseEngine.Night] {
        var nights: [CyclePhaseEngine.Night] = []
        var idx = 0
        for _ in 0..<cycles {
            for dayInCycle in 0..<cycleLen {
                let day = CyclePhaseEngine.shiftDay(start, by: idx)!
                let luteal = dayInCycle >= (cycleLen - lutealLen)
                let tempZ = luteal ? 1.4 : -0.2
                let rhrZ = luteal ? 1.0 : -0.1
                let hrvZ = luteal ? -1.0 : 0.1     // HRV DROPS in luteal (negative z)
                nights.append(.init(day: day, tempZ: tempZ, rhrZ: rhrZ, hrvZ: hrvZ))
                idx += 1
            }
        }
        return nights
    }

    // MARK: - Biphasic series classifies correctly

    func testLutealNightClassifiesLuteal() {
        // End the series deep inside a luteal run.
        let nights = biphasic(cycles: 3)
        let r = CyclePhaseEngine.classify(nights, baselineUsable: true)
        XCTAssertEqual(r.phase, .luteal)
        XCTAssertNotEqual(r.confidence, .learning)
        XCTAssertFalse(r.shiftMarkers.isEmpty)
        // Every classified night carries its fused index, the series the shift rule reads (`CycleShiftRule`).
        XCTAssertEqual(r.nights.count, nights.count)
        XCTAssertEqual(r.nights.first?.day, nights.first?.day)
    }

    func testFollicularNightClassifiesFollicular() {
        // 3 full cycles (luteal ends each) + a short follicular run, so the LAST night is follicular.
        var nights = biphasic(cycles: 3)
        let startNext = CyclePhaseEngine.shiftDay(nights.last!.day, by: 1)!
        for i in 0..<8 {                          // 8 follicular nights past the last luteal
            let day = CyclePhaseEngine.shiftDay(startNext, by: i)!
            nights.append(.init(day: day, tempZ: -0.2, rhrZ: -0.1, hrvZ: 0.1))
        }
        let r = CyclePhaseEngine.classify(nights, baselineUsable: true)
        XCTAssertEqual(r.phase, .follicular)
    }

    /// The cycle length comes from the logged period starts only (decision 2026-12-10). It used to be the median gap
    /// between elevation edges, which this test pinned on a clean synthetic series; on a real wrist noise opens an edge
    /// almost every night, so that length was found in none of the research runs and the test asserted a case that
    /// does not occur.
    func testCycleLengthComesFromLoggedStartsOnly() {
        let nights = biphasic(cycles: 4, cycleLen: 28)
        let unlogged = CyclePhaseEngine.classify(nights, baselineUsable: true)
        XCTAssertNil(unlogged.cycleLengthDays, "temperature edges never give a length")
        XCTAssertEqual(unlogged.confidence, .building)

        let starts = (0..<4).map { CyclePhaseEngine.shiftDay(nights[0].day, by: $0 * 28)! }
        let logged = CyclePhaseEngine.classify(nights, baselineUsable: true, loggedPeriodStarts: starts)
        XCTAssertEqual(logged.cycleLengthDays, 28)
        XCTAssertEqual(logged.confidence, .solid)
        XCTAssertEqual(CyclePhaseEngine.loggedCycleLength(starts), 28)
    }

    func testLoggedCycleLengthIsTheMedianPlausibleGap() {
        XCTAssertNil(CyclePhaseEngine.loggedCycleLength([]))
        XCTAssertNil(CyclePhaseEngine.loggedCycleLength(["2026-01-01"]))
        // 10 days (a second log in one period) and 60 days (a missed log) are left out.
        XCTAssertEqual(CyclePhaseEngine.loggedCycleLength(["2026-01-01", "2026-01-11", "2026-02-09", "2026-04-10",
                                                           "2026-05-10"]), 30)
        XCTAssertEqual(CyclePhaseEngine.loggedCycleLength(["2026-03-01", "2026-01-01", "2026-01-30"]), 30)
    }

    func testCycleDayEstimateIsARangeNotAPoint() {
        let nights = biphasic(cycles: 3)
        let r = CyclePhaseEngine.classify(nights, baselineUsable: true,
                                          loggedPeriodStarts: [CyclePhaseEngine.shiftDay(nights[0].day, by: 56)!])
        XCTAssertNotNil(r.cycleDayLow)
        XCTAssertNotNil(r.cycleDayHigh)
        if let lo = r.cycleDayLow, let hi = r.cycleDayHigh {
            XCTAssertLessThan(lo, hi)          // a genuine range, never a single confident day
        }
    }

    // MARK: - Next-period output is a WINDOW, never a single date

    func testNextPeriodIsAWindowOneLoggedCycleOn() throws {
        let nights = Array(biphasic(cycles: 4).dropLast(5))     // the last night lies before the window opens
        let starts = (0..<4).map { CyclePhaseEngine.shiftDay(nights[0].day, by: $0 * 28)! }
        let r = CyclePhaseEngine.classify(nights, baselineUsable: true, loggedPeriodStarts: starts)
        let w = try XCTUnwrap(r.nextPeriodWindow)
        XCTAssertLessThan(w.earliestDay, w.latestDay)       // a range, not a hard date
        let trueNextStart = try XCTUnwrap(CyclePhaseEngine.shiftDay(starts.last!, by: 28))
        XCTAssertEqual(CyclePhaseEngine.daysBetween(trueNextStart, w.earliestDay), -2)
        XCTAssertEqual(CyclePhaseEngine.daysBetween(trueNextStart, w.latestDay), 2)
    }

    /// Without a logged start there is no cycle day and no next-period window (decision 2026-12-10). The old
    /// temperature-only window counted one luteal phase on from the last elevation edge, which this test pinned on a
    /// clean series; on a real wrist that edge is a single warm night, so the window moved almost nightly.
    func testWithoutALoggedStartThereIsNoCycleDayOrWindow() {
        let r = CyclePhaseEngine.classify(biphasic(cycles: 4), baselineUsable: true)
        XCTAssertNil(r.nextPeriodWindow)
        XCTAssertNil(r.cycleDayLow)
        XCTAssertNil(r.cycleDayHigh)
        XCTAssertNotEqual(r.phase, .learning)
    }

    // MARK: - Flat / irregular → "no clear pattern", never a fabricated phase

    func testFlatSeriesYieldsUnknownNotAPhase() {
        // No elevation anywhere → no onset → unknown, with shiftMarkers empty.
        var nights: [CyclePhaseEngine.Night] = []
        for i in 0..<60 {
            let day = CyclePhaseEngine.shiftDay("2026-01-01", by: i)!
            nights.append(.init(day: day, tempZ: 0.05, rhrZ: 0.0, hrvZ: 0.0))
        }
        let r = CyclePhaseEngine.classify(nights, baselineUsable: true)
        XCTAssertEqual(r.phase, .unknown)
        XCTAssertNil(r.cycleLengthDays)
        XCTAssertNil(r.nextPeriodWindow)
    }

    // MARK: - Gates: < 1.5 cycles, untrusted baseline → learning

    func testInsufficientDataIsLearning() {
        let nights = biphasic(cycles: 1, cycleLen: 28)   // 28 < 42 nights
        let r = CyclePhaseEngine.classify(nights, baselineUsable: true)
        XCTAssertEqual(r.phase, .learning)
        XCTAssertEqual(r.confidence, .learning)
    }

    func testUnusableBaselineIsLearning() {
        let nights = biphasic(cycles: 3)
        let r = CyclePhaseEngine.classify(nights, baselineUsable: false)
        XCTAssertEqual(r.phase, .learning)
    }

    // MARK: - Logged-period mode: agrees, and a mistimed log is flagged

    func testLoggedPeriodMistimedIsFlagged() {
        // Anchor a logged "period start" implausibly far before the latest night (> max cycle).
        let nights = biphasic(cycles: 3)
        let lastDay = nights.last!.day
        let badStart = CyclePhaseEngine.shiftDay(lastDay, by: -50)!
        let r = CyclePhaseEngine.classify(nights, baselineUsable: true, loggedPeriodStarts: [badStart])
        XCTAssertTrue(r.note.lowercased().contains("logged"))
    }

    // MARK: - No fertility / contraception language anywhere (banned strings)

    func testNoFertilityOrContraceptionLanguage() {
        let banned = ["fertile", "fertility", "safe day", "safe days", "ovulation prediction",
                      "contracept", "conceive", "conception", "pregnan"]
        // Exercise multiple phases + the awareness line.
        let series: [[CyclePhaseEngine.Night]] = [
            biphasic(cycles: 3),
            Array(biphasic(cycles: 3).dropLast(6)),
            (0..<60).map { CyclePhaseEngine.Night(day: CyclePhaseEngine.shiftDay("2026-01-01", by: $0)!,
                                                  tempZ: 0.05, rhrZ: 0, hrvZ: 0) },
        ]
        for nights in series {
            let note = CyclePhaseEngine.classify(nights, baselineUsable: true).note.lowercased()
            for b in banned { XCTAssertFalse(note.contains(b), "note contained banned term \(b): \(note)") }
        }
        let awareness = CyclePhaseEngine.awarenessLine.lowercased()
        for b in banned {
            // The awareness line legitimately contains "contraception" via "not contraception"; allow only that.
            if b == "contracept" { continue }
            XCTAssertFalse(awareness.contains(b))
        }
        XCTAssertTrue(CyclePhaseEngine.awarenessLine.contains("not contraception"))
    }

    // MARK: - Fusion math

    func testFusedIndexNegatesHRVAndRenormalises() {
        // Temp-only night: index == tempZ exactly (renormalised over the single present weight).
        XCTAssertEqual(CyclePhaseEngine.fusedIndex(tempZ: 1.5, rhrZ: nil, hrvZ: nil)!, 1.5, accuracy: 1e-9)
        // All three present: (0.6·1 + 0.2·1 + 0.2·(−(−1))) / 1.0 = 1.0
        XCTAssertEqual(CyclePhaseEngine.fusedIndex(tempZ: 1, rhrZ: 1, hrvZ: -1)!, 1.0, accuracy: 1e-9)
        // No signal → nil.
        XCTAssertNil(CyclePhaseEngine.fusedIndex(tempZ: nil, rhrZ: nil, hrvZ: nil))
    }
}
