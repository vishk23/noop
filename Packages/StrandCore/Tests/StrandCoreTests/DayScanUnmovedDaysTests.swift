import XCTest
@testable import StrandCore

/// A day the scan derived again only to bring its detected workouts did not move; any other miss means it did.
final class DayScanUnmovedDaysTests: XCTestCase {
    private let onlyWorkouts = [DailyAnalysis.newerDayMovedMiss]

    func testADayDerivedOnlyForItsWorkoutsIsUnmoved() {
        let unmoved = DailyAnalysis.unmovedDays(reused: ["2026-12-01"],
                                                reuseMisses: [(day: "2026-12-02", misses: onlyWorkouts)])
        XCTAssertEqual(unmoved, ["2026-12-01", "2026-12-02"])
    }

    func testARealMissWinsOverAWorkoutsOnlyEntryForTheSameDay() {
        let unmoved = DailyAnalysis.unmovedDays(reused: [], reuseMisses: [
            (day: "2026-12-02", misses: onlyWorkouts),
            (day: "2026-12-02", misses: ["inputRevision"]),
        ])
        XCTAssertTrue(unmoved.isEmpty, "a day with a real miss moved, whatever else was recorded for it")
    }

    func testADayWithNothingToCompareMoved() {
        let unmoved = DailyAnalysis.unmovedDays(reused: [], reuseMisses: [(day: "2026-12-03", misses: ["noStoredFingerprint"])])
        XCTAssertTrue(unmoved.isEmpty)
    }
}
