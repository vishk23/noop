import XCTest
@testable import StrandAnalytics

final class WeekRecapRuleTests: XCTestCase {
    // 2026-12-07 is a Monday.
    private func days(from start: String, count: Int, sleep: Double?, charge: Double?, steps: Double?) -> [WeekRecapRule.Day] {
        (0..<count).map { .init(day: HealthspanWindow.dayKey(start, plus: $0), sleepMin: sleep, charge: charge, steps: steps) }
    }

    func testMondayReviewsLastWeekAgainstTheOneBefore() {
        let rows = days(from: "2026-11-23", count: 7, sleep: 420, charge: 60, steps: 8000)
            + days(from: "2026-11-30", count: 7, sleep: 440, charge: 57, steps: 8604)
        let f = WeekRecapRule.evaluate(rows, today: "2026-12-07", firstWeekday: 2)
        XCTAssertEqual(f?.weekStart, "2026-11-30")
        XCTAssertEqual(f?.numbers, ["sleepMin": 440, "sleepMinDelta": 20, "charge": 57, "chargeDelta": -3,
                                    "steps": 8600, "stepsDelta": 600])
    }

    func testOnlyOnTheFirstDayOfTheWeek() {
        let rows = days(from: "2026-11-30", count: 7, sleep: 440, charge: 57, steps: 8600)
        XCTAssertNil(WeekRecapRule.evaluate(rows, today: "2026-12-08", firstWeekday: 2))
        XCTAssertNil(WeekRecapRule.evaluate(rows, today: "2026-12-07", firstWeekday: 1))
        XCTAssertNotNil(WeekRecapRule.evaluate(days(from: "2026-11-29", count: 7, sleep: 440, charge: 57, steps: nil),
                                               today: "2026-12-06", firstWeekday: 1))
    }

    func testAThinWeekSaysNothingAndAThinWeekBeforeHasNoComparison() {
        XCTAssertNil(WeekRecapRule.evaluate(days(from: "2026-11-30", count: 3, sleep: 440, charge: 57, steps: 8600),
                                            today: "2026-12-07", firstWeekday: 2))
        let f = WeekRecapRule.evaluate(days(from: "2026-11-30", count: 7, sleep: 440, charge: 57, steps: nil),
                                       today: "2026-12-07", firstWeekday: 2)
        XCTAssertEqual(f?.numbers, ["sleepMin": 440, "charge": 57])
    }
}
