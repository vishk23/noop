import XCTest
@testable import StrandTraining

/// Strength and running in one week (Q73).
final class HybridWeekTests: XCTestCase {
    func testHeavyLegsTheDayBeforeTheLongRunConflictAndMoveAway() {
        let week: [HybridWeek.Planned] = [
            .init(weekday: .monday, item: .strength(legsHeavy: false, minutes: 45)),
            .init(weekday: .wednesday, item: .run(key: true, minutes: 40)),
            .init(weekday: .saturday, item: .strength(legsHeavy: true, minutes: 50)),
            .init(weekday: .sunday, item: .run(key: true, minutes: 90)),
        ]
        let c = HybridWeek.conflicts(week)
        XCTAssertEqual(c.count, 1)
        XCTAssertEqual(c.first?.strengthDay, .saturday)
        XCTAssertEqual(c.first?.runDay, .sunday)
        // Thursday: Wednesday's key run is past, Sunday is three days away.
        XCTAssertEqual(c.first?.moveTo, .thursday)
    }

    func testTheWeekWrapsFromSundayToMonday() {
        let week: [HybridWeek.Planned] = [
            .init(weekday: .sunday, item: .strength(legsHeavy: true, minutes: 50)),
            .init(weekday: .monday, item: .run(key: true, minutes: 40)),
        ]
        XCTAssertEqual(HybridWeek.conflicts(week).first?.runDay, .monday)
    }

    func testEasyRunsAndUpperBodyDaysNeverConflict() {
        let week: [HybridWeek.Planned] = [
            .init(weekday: .monday, item: .strength(legsHeavy: false, minutes: 45)),
            .init(weekday: .tuesday, item: .run(key: true, minutes: 40)),
            .init(weekday: .thursday, item: .strength(legsHeavy: true, minutes: 45)),
            .init(weekday: .friday, item: .run(key: false, minutes: 30)),
        ]
        XCTAssertTrue(HybridWeek.conflicts(week).isEmpty)
    }

    func testOneBudgetAndTheTaper() {
        let week: [HybridWeek.Planned] = [.init(weekday: .monday, item: .strength(legsHeavy: false, minutes: 60)),
                                          .init(weekday: .tuesday, item: .run(key: false, minutes: 40))]
        XCTAssertTrue(HybridWeek.fits(week, budgetMinutes: 100))
        XCTAssertFalse(HybridWeek.fits(week, budgetMinutes: 90))
        XCTAssertEqual(HybridWeek.taperedSets(10, weeksToRace: 1), 7)
        XCTAssertEqual(HybridWeek.taperedSets(10, weeksToRace: 0), 5)
        XCTAssertEqual(HybridWeek.taperedSets(10, weeksToRace: 5), 10)
        XCTAssertEqual(HybridWeek.taperedSets(10, weeksToRace: nil), 10)
    }
}

final class HybridWeekPlanTests: XCTestCase {
    func testRunDaysBecomeKeyByLongOrHarder() {
        let long = PlannedDay(id: "a", day: "2026-12-06", source: .runPlan, intent: .easy, family: .running,
                              title: "race-long", durationMin: 70, detail: nil, createdAt: 0, updatedAt: 0)
        let easy = PlannedDay(id: "b", day: "2026-12-03", source: .runPlan, intent: .easy, family: .running,
                              title: "race-easy", durationMin: 40, detail: nil, createdAt: 0, updatedAt: 0)
        let week = HybridWeek.planned(routines: [:], exercises: [:], runs: [long, easy])
        XCTAssertEqual(week.map(\.weekday), [.thursday, .sunday])
        XCTAssertEqual(week.last?.item, .run(key: true, minutes: 70))
        XCTAssertEqual(week.first?.item, .run(key: false, minutes: 40))
    }
}
