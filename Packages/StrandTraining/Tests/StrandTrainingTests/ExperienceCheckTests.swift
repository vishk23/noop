import XCTest
@testable import StrandTraining

final class ExperienceCheckTests: XCTestCase {
    func days(weeks: Int, perWeek: Int, endingOn end: String) -> [String] {
        (0..<weeks).flatMap { w in (0..<perWeek).map { PlannedWeek.addDays(end, -(w * 7) - $0) } }
    }

    func testTheLogPresetsTheLevel() {
        let today = "2026-12-01"
        XCTAssertNil(ExperienceCheck.suggest(sessionDays: [], today: today))
        XCTAssertEqual(ExperienceCheck.suggest(sessionDays: days(weeks: 10, perWeek: 3, endingOn: today), today: today)?.experience, .beginner)
        XCTAssertEqual(ExperienceCheck.suggest(sessionDays: days(weeks: 30, perWeek: 2, endingOn: today), today: today)?.experience, .intermediate)
        XCTAssertEqual(ExperienceCheck.suggest(sessionDays: days(weeks: 110, perWeek: 3, endingOn: today), today: today)?.experience, .advanced)
        // One session a week is not regular.
        XCTAssertNil(ExperienceCheck.suggest(sessionDays: days(weeks: 40, perWeek: 1, endingOn: today), today: today))
    }
}
