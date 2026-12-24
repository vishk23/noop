import XCTest
@testable import StrandAnalytics

final class DayStreakRuleTests: XCTestCase {
    private func run(_ n: Int, endingOn end: String) -> (keys: [String], flags: [Bool]) {
        let keys = (0..<n).map { HealthspanWindow.dayKey(end, plus: $0 - (n - 1)) }
        return (keys, Array(repeating: true, count: n))
    }

    func testARoundLengthIsToldWithItsFirstDay() {
        let r = run(7, endingOn: "2026-12-08")
        XCTAssertEqual(DayStreakRule.evaluate(dayKeys: r.keys, qualified: r.flags, today: "2026-12-08"),
                       .init(days: 7, runStart: "2026-12-02"))
    }

    func testOtherLengthsStayQuiet() {
        for n in [1, 6, 8, 13, 29, 99, 101] {
            let r = run(n, endingOn: "2026-12-08")
            XCTAssertNil(DayStreakRule.evaluate(dayKeys: r.keys, qualified: r.flags, today: "2026-12-08"), "\(n)")
        }
    }

    func testARunEndingYesterdayCountsWhileTodayHasNoScore() {
        let r = run(14, endingOn: "2026-12-07")
        XCTAssertEqual(DayStreakRule.evaluate(dayKeys: r.keys, qualified: r.flags, today: "2026-12-08"),
                       .init(days: 14, runStart: "2026-11-24"))
    }

    func testAGapStartsAgain() {
        var r = run(10, endingOn: "2026-12-08")
        r.flags[2] = false
        XCTAssertEqual(DayStreakRule.evaluate(dayKeys: r.keys, qualified: r.flags, today: "2026-12-08")?.days, 7)
    }
}
