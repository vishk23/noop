import XCTest
@testable import StrandTraining

/// The running plan's ambitious tier: weeks towards a race from `RunWeekPlanner`, written as plan days.
final class AmbitiousRunPlanTests: XCTestCase {
    private let plan = LadderPlan(kind: .run, tier: .ambitious, weekdays: [.tuesday, .thursday, .sunday],
                                  startedOn: "2026-11-30", raceDay: "2027-02-28", raceDistance: "half",
                                  startMinutes: 150)

    func testAnOldPlanWithoutARaceStillDecodes() {
        let old = #"{"kind":"run","tier":"leisure","weekdays":[1,3],"startedOn":"2026-10-01","startStep":2}"#
        let decoded = LadderPlan.decode(old)
        XCTAssertEqual(decoded?.tier, .leisure)
        XCTAssertNil(decoded?.raceDay)
        XCTAssertEqual(LadderPlan.decode(plan.encoded()), plan)
    }

    func testWeeksCountDownToTheRace() {
        XCTAssertEqual(plan.weeksToRace(from: "2027-02-21"), 1)
        XCTAssertEqual(plan.weeksToRace(from: "2027-02-28"), 0)
        XCTAssertNil(plan.weeksToRace(from: "2027-03-01"))
    }

    func testTheFirstWeekLaysOutEasyHardAndLong() {
        let days = LadderProgress.entries(plan: plan, from: "2026-11-30", to: "2026-12-06", step: 0,
                                          longestRecentMinutes: 70, now: 0)
        XCTAssertEqual(days.map(\.day), ["2026-12-01", "2026-12-03", "2026-12-06"])
        XCTAssertEqual(days.compactMap(LadderProgress.step(of:)).map(\.id),
                       ["race-threshold", "race-easy", "race-long"])
        XCTAssertEqual(days.compactMap(\.durationMin).reduce(0, +), 150, accuracy: 3)
        XCTAssertTrue(days.allSatisfy { ($0.durationMin ?? 0) <= 77 }, "110 % of the longest recent run")
    }

    func testThePlanStopsBeforeTheRaceAndTapers() {
        let lastWeeks = LadderProgress.entries(plan: plan, from: "2027-02-15", to: "2027-03-07", step: 0,
                                               longestRecentMinutes: 200, now: 0)
        XCTAssertTrue(lastWeeks.allSatisfy { $0.day < "2027-02-28" })
        let taper = LadderProgress.plannedWeekMinutes(plan: plan, index: 12)
        let before = LadderProgress.plannedWeekMinutes(plan: plan, index: 11)
        XCTAssertLessThan(taper, before)
    }
}
