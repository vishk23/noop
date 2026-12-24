import Foundation
import WhoopStore
import XCTest
@testable import StrandCore

/// The usual range per sleep stage (`StageTypicalRange`) that the stages graph states when a stage is tapped,
/// on the Mac, the iPhone and Android alike.
final class StageTypicalRangeTests: XCTestCase {

    private func row(asleep: Double? = nil, light: Double? = nil, deep: Double? = nil, rem: Double? = nil,
                     efficiency: Double? = nil) -> StageTypicalRange.NightRow {
        StageTypicalRange.NightRow(asleepMin: asleep, lightMin: light, deepMin: deep, remMin: rem,
                                   efficiency: efficiency)
    }

    /// Below five nights with a value there is no usual yet.
    func testNoRangeBelowFiveNights() {
        let nights = (0..<4).map { row(rem: Double(90 + $0)) }
        XCTAssertNil(StageTypicalRange.range(.rem, nights: nights))
        XCTAssertNotNil(StageTypicalRange.range(.rem, nights: nights + [row(rem: 100)]))
    }

    /// The middle half of the nights, interpolated between ranks, with the mean beside it.
    func testQuartilesAndMean() {
        let nights = [60.0, 70, 80, 90, 100].map { row(deep: $0) }
        let r = StageTypicalRange.range(.deep, nights: nights)!
        XCTAssertEqual(r.lo, 70, accuracy: 0.0001)
        XCTAssertEqual(r.hi, 90, accuracy: 0.0001)
        XCTAssertEqual(r.mean, 80, accuracy: 0.0001)

        let six = [60.0, 70, 80, 90, 100, 110].map { row(light: $0) }
        let r6 = StageTypicalRange.range(.light, nights: six)!
        XCTAssertEqual(r6.lo, 72.5, accuracy: 0.0001)   // index 1.25
        XCTAssertEqual(r6.hi, 97.5, accuracy: 0.0001)   // index 3.75
    }

    /// Only the last thirty nights count, and nights without the value or with zero are skipped.
    func testLastThirtyNightsAndMissingValues() {
        let old = (0..<30).map { _ in row(rem: 500) }
        let recent = (0..<30).map { i in row(rem: i % 3 == 0 ? nil : (i % 3 == 1 ? 0 : 100)) }
        // Of the recent thirty only ten carry REM, all at 100; the 500s are out of the window.
        let r = StageTypicalRange.range(.rem, nights: old + recent)!
        XCTAssertEqual(r.lo, 100)
        XCTAssertEqual(r.hi, 100)
    }

    /// Awake is derived from time asleep and efficiency; efficiency arrives as a fraction or a percentage, and a
    /// value at or below 30 % is skipped.
    func testAwakeFromEfficiency() {
        let fraction = (0..<5).map { _ in row(asleep: 450, efficiency: 0.9) }
        XCTAssertEqual(StageTypicalRange.range(.wake, nights: fraction)!.lo, 50, accuracy: 0.0001)
        let percent = (0..<5).map { _ in row(asleep: 450, efficiency: 90) }
        XCTAssertEqual(StageTypicalRange.range(.wake, nights: percent)!.hi, 50, accuracy: 0.0001)
        let broken = (0..<5).map { _ in row(asleep: 450, efficiency: 0.25) }
        XCTAssertNil(StageTypicalRange.range(.wake, nights: broken))
    }

    /// Nil reads time asleep.
    func testTimeAsleep() {
        let nights = [400.0, 420, 440, 460, 480].map { row(asleep: $0) }
        XCTAssertEqual(StageTypicalRange.range(nil, nights: nights)!.mean, 440, accuracy: 0.0001)
    }

    /// Above the top, below the bottom, inside (edges included) about the usual.
    func testVerdict() {
        let r = StageTypicalRange.Range(lo: 70, hi: 90, mean: 80)
        XCTAssertEqual(StageTypicalRange.verdict(minutes: 91, range: r), .above)
        XCTAssertEqual(StageTypicalRange.verdict(minutes: 69, range: r), .below)
        XCTAssertEqual(StageTypicalRange.verdict(minutes: 90, range: r), .about)
        XCTAssertEqual(StageTypicalRange.verdict(minutes: 70, range: r), .about)
    }

    /// The day-row overload reads the same columns the Mac views read.
    func testDayRows() {
        let days = (1...5).map { i in
            DailyMetric(day: "2026-10-0\(i)", totalSleepMin: 450, efficiency: 0.9, deepMin: 80, remMin: 100,
                        lightMin: 250, disturbances: nil, restingHr: nil, avgHrv: nil, recovery: nil,
                        strain: nil, exerciseCount: nil)
        }
        XCTAssertEqual(StageTypicalRange.range(.light, days: days)!.mean, 250, accuracy: 0.0001)
        XCTAssertEqual(StageTypicalRange.range(.wake, days: days)!.mean, 50, accuracy: 0.0001)
    }

    /// A past night is measured against the nights filed before it, never against itself or later weeks.
    func testRangeBeforeADayReadsOnlyTheNightsBeforeIt() {
        let early = (1...6).map { StageTypicalRange.NightRow(asleepMin: 420, lightMin: nil, deepMin: nil,
                                                              remMin: 60, efficiency: nil,
                                                              day: String(format: "2026-10-%02d", $0)) }
        let late = (1...6).map { StageTypicalRange.NightRow(asleepMin: 420, lightMin: nil, deepMin: nil,
                                                             remMin: 120, efficiency: nil,
                                                             day: String(format: "2026-12-%02d", $0)) }
        let all = early + late
        XCTAssertEqual(StageTypicalRange.range(.rem, nights: all, before: "2026-11-01")?.hi, 60)
        XCTAssertEqual(StageTypicalRange.range(.rem, nights: all)?.hi, 120, "without a day the newest nights count")
        XCTAssertNil(StageTypicalRange.range(.rem, nights: all, before: "2026-10-05"),
                     "four nights before the day are too few for a range")
        let undated = StageTypicalRange.NightRow(asleepMin: 420, lightMin: nil, deepMin: nil, remMin: 300,
                                                 efficiency: nil)
        XCTAssertEqual(StageTypicalRange.range(.rem, nights: early + [undated], before: "2026-11-01")?.hi, 60,
                       "a row without a day is left out when a day is asked for")
    }
}
