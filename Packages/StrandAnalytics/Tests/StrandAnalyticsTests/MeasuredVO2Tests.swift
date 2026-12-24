import XCTest
@testable import StrandAnalytics

/// Pins the one measured VO₂max (phase 3, Q31 and Q76): entered, else Apple Health, else Health Connect.
final class MeasuredVO2Tests: XCTestCase {
    private let today = "2026-11-30"

    func testAnEnteredValueLeadsForAYear() {
        let reading = MeasuredVO2.resolve(manual: ("2026-01-10", 48), appleHealth: [("2026-11-28", 41)],
                                          healthConnect: [("2026-11-29", 44)], through: today)
        XCTAssertEqual(reading?.source, .lab)
        XCTAssertEqual(reading?.value, 48)
        XCTAssertEqual(reading?.day, "2026-01-10")
        XCTAssertNil(reading?.note)
    }

    func testAnEnteredValueOlderThanAYearGivesWayToApple() {
        let reading = MeasuredVO2.resolve(manual: ("2025-10-01", 48), appleHealth: [("2026-11-20", 41), ("2026-11-28", 42)],
                                          through: today)
        XCTAssertEqual(reading?.source, .appleHealth)
        XCTAssertEqual(reading?.value, 42)
        XCTAssertEqual(reading?.day, "2026-11-28")
        // The "watch reads low" note stays off until its source is checked (§9.6).
        XCTAssertFalse(MeasuredVO2.watchNoteVerified)
        XCTAssertNil(reading?.note)
        XCTAssertNil(reading?.plainNote)
    }

    func testSavedEstimateTilesReadTheMeasuredValue() {
        XCTAssertEqual(MeasuredVO2.headlineKey("vo2max_est"), "vo2max")
        XCTAssertEqual(MeasuredVO2.headlineKey("vo2max"), "vo2max")
        XCTAssertEqual(MeasuredVO2.headlineKey("hrv"), "hrv")
    }

    func testHealthConnectOnlyWithoutAppleAndNothingIsNeverAnEstimate() {
        XCTAssertEqual(MeasuredVO2.resolve(manual: nil, appleHealth: [], healthConnect: [("2026-11-01", 44)],
                                           through: today)?.source, .healthConnect)
        XCTAssertNil(MeasuredVO2.resolve(manual: nil, appleHealth: [], healthConnect: [], through: today))
        // A future or zero reading is never the headline.
        XCTAssertNil(MeasuredVO2.resolve(manual: ("2026-12-05", 50), appleHealth: [("2026-11-01", 0)], through: today))
    }

    func testTheLineStaysInsideTheHeadlineSource() {
        let apple = [("2026-11-01", 40.0), ("2026-11-15", 41.0)]
        let reading = MeasuredVO2.resolve(manual: nil, appleHealth: apple, healthConnect: [("2026-11-20", 45)],
                                          through: today)
        let line = MeasuredVO2.line(for: reading, appleHealth: apple, healthConnect: [("2026-11-20", 45)], through: today)
        XCTAssertEqual(line.map(\.value), [40, 41])
        XCTAssertEqual(Set(line.map(\.segment)), ["apple-health"])
    }
}
