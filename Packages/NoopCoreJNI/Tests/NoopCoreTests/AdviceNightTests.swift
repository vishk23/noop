import XCTest
import StrandAnalytics
@testable import NoopCore

/// #108: after midday the morning advice said last night was not measured while the Sleep tab showed it. The
/// advice read the night from Charge alone; a night that was slept and staged but has no Charge yet (a baseline
/// still forming, a night staged from heart rate without HRV) was called missing. A measured night without a
/// Charge is "not scored yet", never "not measured".
final class AdviceNightTests: XCTestCase {
    func testAChargeMeansScored() {
        XCTAssertEqual(TrainingGuidanceReader.adviceNight(charge: 55, sleptMinutes: 420, hour: 8), .scored)
    }

    func testSleepWithoutChargeAfterMiddayIsPendingNotMissing() {
        XCTAssertEqual(TrainingGuidanceReader.adviceNight(charge: nil, sleptMinutes: 410, hour: 15), .pending)
    }

    func testNoSleepAndNoChargeIsPendingBeforeMiddayAndMissingAfter() {
        XCTAssertEqual(TrainingGuidanceReader.adviceNight(charge: nil, sleptMinutes: nil, hour: 9), .pending)
        XCTAssertEqual(TrainingGuidanceReader.adviceNight(charge: nil, sleptMinutes: 0, hour: 13), .missing)
    }
}
