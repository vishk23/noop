import XCTest
@testable import StrandTraining

final class WeekReviewTests: XCTestCase {
    let today = "2026-12-01"

    func testALongTermGoalStaysCalm() {
        let r = WeekReview.make(done: 2, planned: 3, intent: PlanIntent(goal: .healthy), today: today)
        XCTAssertEqual(r.first, .some(done: 2, planned: 3))
        XCTAssertEqual(r.second, .keepGoing)
        XCTAssertEqual(WeekReview.make(done: 0, planned: 3, intent: nil, today: today).second, .fitToWeek)
    }

    func testADateCountsTheWeeksLeft() {
        let dated = PlanIntent(goal: .stronger, dueDay: "2026-12-29")
        XCTAssertEqual(WeekReview.make(done: 3, planned: 3, intent: dated, today: today).second, .weeksLeft(4))
    }

    func testADateThatMattersSaysWhenSessionsWereMissed() {
        let important = PlanIntent(goal: .stronger, dueDay: "2026-12-29", important: true)
        XCTAssertEqual(WeekReview.make(done: 1, planned: 3, intent: important, today: today).second,
                       .missedImportant(weeksLeft: 4))
        XCTAssertEqual(WeekReview.make(done: 3, planned: 3, intent: important, today: today).second, .weeksLeft(4))
        XCTAssertEqual(WeekReview.make(done: 3, planned: 3, intent: important, today: "2026-12-29").second, .dateReached)
        XCTAssertEqual(WeekReview.make(done: 3, planned: 3, intent: important, today: "2027-02-01").second, .keepGoing)
    }
}
