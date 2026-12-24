import XCTest
import StrandTraining
@testable import StrandCore

/// The strength planner's eating card: a new plan knows the wearer lifts, an existing plan only takes the goal.
final class PlanEatingGoalTests: XCTestCase {

    func testANewPlanStartsFromTodayAndKnowsTheWearerLifts() {
        let plan = PlanEatingGoal.apply(.recomp, to: nil, today: "2026-12-07", weightKg: 80, now: 0)
        XCTAssertEqual(plan?.goal, .recomp)
        XCTAssertEqual(plan?.strength, true)
        XCTAssertEqual(plan?.startDay, "2026-12-07")
    }

    func testNoWeightNoNewPlan() {
        XCTAssertNil(PlanEatingGoal.apply(.lose, to: nil, today: "2026-12-07", weightKg: nil, now: 0))
    }

    func testAnExistingPlanKeepsItsDialsAndTakesTheGoal() {
        let old = DietPlan(goal: .lose, pacePercent: 0.7, startDay: "2026-10-01", startWeightKg: 90)
        let next = PlanEatingGoal.apply(.gain, to: old, today: "2026-12-07", weightKg: 85, now: 0)
        XCTAssertEqual(next?.goal, .gain)
        XCTAssertEqual(next?.pacePercent, 0.7)
        XCTAssertEqual(next?.startDay, "2026-12-07")
        XCTAssertEqual(next?.strength, true)
    }

    func testEnduranceOnlyPlanDoesNotMarkStrength() {
        let fresh = PlanEatingGoal.apply(.maintain, to: nil, today: "2026-12-11", weightKg: 70, now: 0, strength: false)
        XCTAssertEqual(fresh?.strength, false)
        let old = DietPlan(goal: .lose, strength: true, startDay: "2026-10-01", startWeightKg: 72)
        XCTAssertEqual(PlanEatingGoal.apply(.maintain, to: old, today: "2026-12-11", weightKg: 70, now: 0,
                                            strength: false)?.strength, false)
    }
}
