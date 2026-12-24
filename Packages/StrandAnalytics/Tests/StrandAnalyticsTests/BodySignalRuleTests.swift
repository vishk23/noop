import XCTest
import WhoopStore
@testable import StrandAnalytics

final class BodySignalRuleTests: XCTestCase {
    /// 40 days from 2026-11-01; resting HR wobbling around 55, the given tail overriding the last nights.
    private func days(rhrTail: [Int] = [], tempTail: [Double] = []) -> [DailyMetric] {
        (0..<40).map { i in
            var rhr = 54 + (i % 3)
            let fromEnd = 40 - i
            if fromEnd <= rhrTail.count { rhr = rhrTail[rhrTail.count - fromEnd] }
            var temp: Double? = 0.05
            if fromEnd <= tempTail.count { temp = tempTail[tempTail.count - fromEnd] }
            return DailyMetric(day: CyclePhaseEngine.shiftDay("2026-11-01", by: i)!, totalSleepMin: 420, efficiency: 0.9,
                               deepMin: 80, remMin: 90, lightMin: 250, disturbances: 1, restingHr: rhr, avgHrv: 60,
                               recovery: 60, strain: 10, exerciseCount: nil, skinTempDevC: temp, respRateBpm: 14)
        }
    }
    private var today: String { CyclePhaseEngine.shiftDay("2026-11-01", by: 39)! }

    func testUsualNightsSayNothing() {
        XCTAssertNil(BodySignalRule.evaluate(days(), today: today, illnessRaised: false, cycleSecondHalf: false,
                                             lastRaisedDay: nil))
    }

    func testThreeOfFourHighNightsWithTheNewestRaiseTheRestingHR() {
        let found = BodySignalRule.evaluate(days(rhrTail: [62, 55, 63, 64]), today: today, illnessRaised: false,
                                            cycleSecondHalf: false, lastRaisedDay: nil)
        guard case .restingHRUp(let nights, let bpm)? = found else { return XCTFail("\(String(describing: found))") }
        XCTAssertEqual(nights, 3)
        XCTAssertGreaterThanOrEqual(bpm, 6)
    }

    func testAnOrdinaryNewestNightKeepsItQuiet() {
        XCTAssertNil(BodySignalRule.evaluate(days(rhrTail: [62, 63, 64, 55]), today: today, illnessRaised: false,
                                             cycleSecondHalf: false, lastRaisedDay: nil))
    }

    func testTwoWarmNightsRaiseTheSkinTemperature() {
        XCTAssertEqual(BodySignalRule.evaluate(days(tempTail: [0.7, 0.8]), today: today, illnessRaised: false,
                                               cycleSecondHalf: false, lastRaisedDay: nil), .skinTempUp)
        XCTAssertNil(BodySignalRule.evaluate(days(tempTail: [0.2, 0.8]), today: today, illnessRaised: false,
                                             cycleSecondHalf: false, lastRaisedDay: nil))
    }

    func testTheIllnessHeadsUpTheCycleAndThePauseKeepItQuiet() {
        let d = days(rhrTail: [62, 55, 63, 64])
        XCTAssertNil(BodySignalRule.evaluate(d, today: today, illnessRaised: true, cycleSecondHalf: false, lastRaisedDay: nil))
        XCTAssertNil(BodySignalRule.evaluate(d, today: today, illnessRaised: false, cycleSecondHalf: true, lastRaisedDay: nil))
        let threeDaysAgo = CyclePhaseEngine.shiftDay(today, by: -3)!
        XCTAssertNil(BodySignalRule.evaluate(d, today: today, illnessRaised: false, cycleSecondHalf: false,
                                             lastRaisedDay: threeDaysAgo))
        // The same day's message stays itself; a week later the family may speak again.
        XCTAssertNotNil(BodySignalRule.evaluate(d, today: today, illnessRaised: false, cycleSecondHalf: false,
                                                lastRaisedDay: today))
        XCTAssertNotNil(BodySignalRule.evaluate(d, today: today, illnessRaised: false, cycleSecondHalf: false,
                                                lastRaisedDay: CyclePhaseEngine.shiftDay(today, by: -7)!))
    }

    func testOldDataSaysNothing() {
        XCTAssertNil(BodySignalRule.evaluate(days(rhrTail: [62, 55, 63, 64]), today: CyclePhaseEngine.shiftDay(today, by: 3)!,
                                             illnessRaised: false, cycleSecondHalf: false, lastRaisedDay: nil))
    }
}
