import XCTest
@testable import StrandTraining

/// The strategy suggested first (round 2 B.4.4).
final class StudioRecommendationTests: XCTestCase {

    private let goals = StudioGoalStack([StudioGoal(id: "a", kind: .race), StudioGoal(id: "b", kind: .strength)])

    private func candidate(_ kind: StudioStrategy.Kind, _ a: Double, _ b: Double, minutes: Int) -> StudioCandidate {
        let plan = StudioPlan(title: "T", goals: goals, availability: StudioAvailability(days: []), setup: StudioSetup(),
                              startDay: "2026-12-14", phases: [], createdAt: 0)
        return StudioCandidate(strategy: kind, plan: plan,
                               outlooks: [StudioGoalOutlook(goalId: "a", measure: .criticalSpeed, now: nil, expected: nil,
                                                            coverage: a),
                                          StudioGoalOutlook(goalId: "b", measure: .oneRepMaxKg, now: nil, expected: nil,
                                                            coverage: b)],
                               weeklyMinutes: minutes, sacrifices: [], conflicts: [])
    }

    func testTheRankWeightedCoverageWins() {
        // Goal 1 first: 1.0 and 0.2 (0.73 weighted); balanced: 0.8 and 0.8 (0.80).
        let picked = PlanSolver.recommended([candidate(.primaryFirst, 1.0, 0.2, minutes: 300),
                                            candidate(.balanced, 0.8, 0.8, minutes: 300),
                                            candidate(.minimal, 0.5, 0.5, minutes: 150)], goals: goals)
        XCTAssertEqual(picked, .balanced)
        // When the first goal's lead is large enough, it wins.
        XCTAssertEqual(PlanSolver.recommended([candidate(.primaryFirst, 1.0, 0.7, minutes: 300),
                                              candidate(.balanced, 0.7, 0.8, minutes: 300)], goals: goals), .primaryFirst)
    }

    func testNearTiesGoToTheShorterWeekThenBalanced() {
        // The same effect for less time wins, even over Balanced.
        XCTAssertEqual(PlanSolver.recommended([candidate(.balanced, 0.5, 0.5, minutes: 90),
                                              candidate(.minimal, 0.5, 0.5, minutes: 60)], goals: goals), .minimal)
        XCTAssertEqual(PlanSolver.recommended([candidate(.primaryFirst, 0.5, 0.5, minutes: 60),
                                              candidate(.balanced, 0.5, 0.5, minutes: 60)], goals: goals), .balanced)
        XCTAssertEqual(PlanSolver.recommended([candidate(.primaryFirst, 0.9, 0.9, minutes: 300),
                                              candidate(.balanced, 0.89, 0.89, minutes: 280)], goals: goals), .balanced)
        XCTAssertEqual(PlanSolver.recommended([candidate(.primaryFirst, 0.9, 0.9, minutes: 300),
                                              candidate(.minimal, 0.89, 0.9, minutes: 180)], goals: goals), .minimal)
        XCTAssertNil(PlanSolver.recommended([], goals: goals))
    }

    func testCoversEveryGoalReadsMost() {
        XCTAssertTrue(PlanSolver.coversEveryGoal(candidate(.balanced, 0.7, 0.65, minutes: 1)))
        XCTAssertFalse(PlanSolver.coversEveryGoal(candidate(.balanced, 0.9, 0.6, minutes: 1)))
    }
}
