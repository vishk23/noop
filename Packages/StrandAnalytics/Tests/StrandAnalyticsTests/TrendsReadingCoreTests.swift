import XCTest
import WhoopStore
@testable import StrandAnalytics

/// Compare's line breaks, pairing and strong/weak verdict; the data basis of a measure; the wear calendar.
final class CompareReadingTests: XCTestCase {

    func testLinesBreakOnlyAcrossGapsLongerThanTwoDays() {
        let days = ["2026-01-01", "2026-01-02", "2026-01-04", "2026-01-08", "2026-01-09", "2026-03-01"]
        // 02 -> 04 is a two-day step (one missing day): joined. 04 -> 08 and 09 -> 03-01 break.
        XCTAssertEqual(CompareReading.runs(days: days), [0, 0, 0, 1, 1, 2])
    }

    func testUnreadableOrBackwardDaysStartANewRun() {
        XCTAssertEqual(CompareReading.runs(days: ["2026-01-05", "garbage", "2026-01-06"]), [0, 1, 2])
        XCTAssertEqual(CompareReading.runs(days: ["2026-01-05", "2026-01-04"]), [0, 1])
        XCTAssertEqual(CompareReading.runs(days: []), [])
    }

    func testSameDayPairingMatchesTheExistingAlignment() {
        let a = [(day: "2026-02-01", value: 1.0), (day: "2026-02-02", value: 2.0), (day: "2026-02-04", value: 4.0)]
        let b = [(day: "2026-02-02", value: 20.0), (day: "2026-02-03", value: 30.0), (day: "2026-02-04", value: 40.0)]
        let paired = CompareReading.paired(a, b)
        XCTAssertEqual(paired.map(\.day), ["2026-02-02", "2026-02-04"])
        let aligned = CorrelationEngine.alignByDay(a, b)
        XCTAssertEqual(paired.map(\.a), aligned.map(\.0))
        XCTAssertEqual(paired.map(\.b), aligned.map(\.1))
    }

    func testShiftReadsTheSecondSeriesLater() {
        let a = [(day: "2026-02-28", value: 1.0), (day: "2026-03-01", value: 2.0)]
        let b = [(day: "2026-03-01", value: 10.0), (day: "2026-03-02", value: 20.0), (day: "2026-03-03", value: 30.0)]
        XCTAssertEqual(CompareReading.paired(a, b, shiftDays: 1),
                       [.init(day: "2026-02-28", a: 1, b: 10), .init(day: "2026-03-01", a: 2, b: 20)])
        XCTAssertEqual(CompareReading.paired(a, b, shiftDays: 2),
                       [.init(day: "2026-02-28", a: 1, b: 20), .init(day: "2026-03-01", a: 2, b: 30)])
    }

    func testSharedDaysNeedEverySeries() {
        XCTAssertEqual(CompareReading.sharedDayCount([["a", "b", "c"], ["b", "c"], ["c", "d"]]), 1)
        XCTAssertEqual(CompareReading.sharedDayCount([["a"]]), 0)
    }

    private func days(_ values: [(Double, Double)]) -> [CompareReading.PairedDay] {
        values.enumerated().map { i, v in
            .init(day: ActivityHeatmap.civilDay(20_000 + i), a: v.0, b: v.1)
        }
    }

    func testVerdictsFollowTheSignificanceRule() {
        let wiggle: [Double] = [3, 1, 4, 1, 5, 9, 2, 6, 5, 3]
        let strong: [CompareReading.PairedDay] = days((0..<20).map { (i: Int) -> (Double, Double) in
            (Double(i), Double(i) * 2 + (i % 2 == 0 ? 0.5 : -0.5))
        })
        let noise: [CompareReading.PairedDay] = days((0..<20).map { (i: Int) -> (Double, Double) in
            (Double(i), wiggle[i % 10])
        })
        let short: [CompareReading.PairedDay] = days([(1, 2), (2, 3), (3, 5), (4, 4), (5, 6)])
        let flat: [CompareReading.PairedDay] = days((0..<10).map { (i: Int) -> (Double, Double) in (Double(i), 5) })
        let read: [CompareReading.PairReading] = CompareReading.read(family: [strong, noise, short, flat])
        XCTAssertEqual(read.map(\.verdict), [CompareReading.Verdict.clear, .unclear, .tooFew, .tooFew])
        XCTAssertEqual(read.map(\.showsFitLine), [true, false, false, false])
        XCTAssertEqual(read[2].n, 5)
        XCTAssertNil(read[3].correlation, "a series that never varies has no correlation")
    }
}

final class DataBasisTests: XCTestCase {

    func testShortWindowsSayACount() {
        let keys = ["2026-03-01", "2026-03-03", "2026-03-03", "2026-03-05", "2026-02-01", "2026-03-09"]
        let b = DataBasis.count(dayKeys: keys, today: "2026-03-07", windowDays: 7, firstWeekday: 2)
        // 03-01 … 03-07: three distinct days; 02-01 is outside, 03-09 is after today.
        XCTAssertEqual(b.days, 3)
        XCTAssertEqual(b.phrase, .count(3))
    }

    func testLongWindowsSayWeeksMeasured() {
        // 2026-03-02 is a Monday. One reading every other week over 26 Monday-first weeks.
        let today = "2026-08-30" // a Sunday, so the window ends on a week's last day
        let keys = stride(from: 0, to: 26, by: 2).map { WeeklyDigestEngine.addDays("2026-03-02", $0 * 7 + 2) }
        let b = DataBasis.count(dayKeys: keys, today: today, windowDays: 182, firstWeekday: 2)
        XCTAssertEqual(b.weeksInWindow, 26)
        XCTAssertEqual(b.weeksMeasured, 13)
        XCTAssertEqual(b.phrase, .weeks(measured: 13, of: 26))
    }

    func testWeekStartChangesTheWeeks() {
        // A Sunday and the Monday after: one week Sunday-first, two weeks Monday-first.
        let keys = ["2026-03-01", "2026-03-02"]
        XCTAssertEqual(DataBasis.count(dayKeys: keys, today: "2026-03-02", windowDays: nil, firstWeekday: 1).weeksMeasured, 1)
        XCTAssertEqual(DataBasis.count(dayKeys: keys, today: "2026-03-02", windowDays: nil, firstWeekday: 2).weeksMeasured, 2)
    }

    func testAllHistoryStartsAtTheEarliestDay() {
        let b = DataBasis.count(dayKeys: ["2026-01-05", "2026-01-06"], today: "2026-01-11", windowDays: nil, firstWeekday: 2)
        XCTAssertEqual(b.weeksInWindow, 1)
        XCTAssertEqual(b.phrase, .count(2))
    }

    func testNothingStoredSaysNothingYet() {
        XCTAssertEqual(DataBasis.count(dayKeys: [String](), today: "2026-01-11", windowDays: 30, firstWeekday: 2).phrase, .nothingYet)
        XCTAssertEqual(DataBasis.count(dayKeys: ["2025-01-01"], today: "2026-01-11", windowDays: 30, firstWeekday: 2).phrase, .nothingYet)
        XCTAssertEqual(DataBasis.count(readings: 0).phrase, .nothingYet)
        XCTAssertEqual(DataBasis.count(readings: 12).phrase, .count(12))
    }

    func testNightlyMeasures() {
        XCTAssertTrue(DataBasis.isNightly(key: "hrv"))
        XCTAssertTrue(DataBasis.isNightly(key: "sleep_total_min"))
        XCTAssertFalse(DataBasis.isNightly(key: "steps"))
        XCTAssertFalse(DataBasis.isNightly(key: "strain"))
    }
}

final class WearCalendarTests: XCTestCase {

    private func row(_ day: String, recovery: Double? = nil, strain: Double? = nil, steps: Int? = nil,
                     exercises: Int? = nil, coverage: Int? = nil) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil,
                    disturbances: nil, restingHr: nil, avgHrv: nil, recovery: recovery, strain: strain,
                    exerciseCount: exercises, steps: steps, energyCoverageSeconds: coverage)
    }

    func testEachDayIsClassifiedFromStoredTables() {
        let metrics = [
            row("2026-04-01", recovery: 60),                    // worn
            row("2026-04-02", strain: 40, steps: 9_000),         // worn, moved
            row("2026-04-03", recovery: 55),                    // worn, workout that day
            row("2026-04-04", steps: 12_000),                    // steps alone are not the strap
            row("2026-04-06", exercises: 1, coverage: 3_600),    // coverage counts as worn, logged exercise
        ]
        let days = WearCalendar.days(from: "2026-04-01", through: "2026-04-06", metrics: metrics,
                                     workoutDays: ["2026-04-03", "2026-04-05"])
        XCTAssertEqual(days.map(\.day), ["2026-04-01", "2026-04-02", "2026-04-03",
                                         "2026-04-04", "2026-04-05", "2026-04-06"])
        XCTAssertEqual(days.map(\.state), [.worn, .wornActive, .wornActive, .notWorn, .notWorn, .wornActive])
        XCTAssertEqual(WearCalendar.tally(days), .init(worn: 1, active: 3, notWorn: 2))
    }

    func testStepThresholdIsInclusive() {
        XCTAssertEqual(WearCalendar.state(row("d", strain: 10, steps: 7_499), hadWorkout: false), .worn)
        XCTAssertEqual(WearCalendar.state(row("d", strain: 10, steps: 7_500), hadWorkout: false), .wornActive)
    }

    func testBackwardBoundsGiveNothing() {
        XCTAssertTrue(WearCalendar.days(from: "2026-04-02", through: "2026-04-01", metrics: [], workoutDays: []).isEmpty)
    }
}
