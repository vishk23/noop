import XCTest
@testable import StrandAnalytics

final class ManualSleepPlanTests: XCTestCase {
    private var berlin: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    /// The night seed ends at 07:00 on the clock, also on the day the clocks change: adding seven hours to
    /// midnight lands on 08:00 after the spring change and 06:00 after the autumn one.
    func testTheNightSeedWakesAtSevenOnClockChangeDays() {
        for (month, day) in [(3, 29), (10, 25), (6, 15)] {
            let dayStart = berlin.date(from: DateComponents(year: 2026, month: month, day: day))!
            let now = berlin.date(byAdding: .day, value: 2, to: dayStart)!
            let seed = ManualSleepPlan.seed(dayStart: dayStart, hasMainSleep: false, now: now, calendar: berlin)
            let wake = Date(timeIntervalSince1970: TimeInterval(seed.end))
            XCTAssertEqual(berlin.component(.hour, from: wake), 7, "\(month)-\(day)")
            XCTAssertEqual(berlin.component(.minute, from: wake), 0, "\(month)-\(day)")
            let bed = Date(timeIntervalSince1970: TimeInterval(seed.start))
            XCTAssertEqual(berlin.component(.hour, from: bed), 23, "\(month)-\(day)")
        }
    }
}
