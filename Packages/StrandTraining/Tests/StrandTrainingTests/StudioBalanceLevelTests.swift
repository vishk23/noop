import XCTest
@testable import StrandTraining

/// Round-2 plan E slice 6: the four balance levels and the offer to step up every four weeks.
final class StudioBalanceLevelTests: XCTestCase {
    private func golferPlan() throws -> StudioPlan {
        let r = StudioPersonaBankTests.personas.first { $0.id == "golfer68" }!.request
        return try XCTUnwrap(PlanSolver.solve(r, catalog: PlanSolverTests.library).first).plan
    }

    private func balanceDrills(_ plan: StudioPlan) -> [StudioDrill] {
        plan.phases.flatMap(\.template).filter { $0.reasons.contains(.balance) }.flatMap { s -> [StudioDrill] in
            if case .mobility(let d) = s.content { return d }
            return []
        }
    }

    func testLevelOneHasNoCuesAndSixtySecondMoves() throws {
        let drills = balanceDrills(try golferPlan())
        XCTAssertFalse(drills.isEmpty)
        XCTAssertTrue(drills.allSatisfy { $0.cue == nil && $0.seconds == 60 })
    }

    func testTheOfferComesEveryFourWeeksAndOnlyToTheTop() throws {
        var plan = try golferPlan()
        XCTAssertFalse(StudioBalanceLevel.offersStepUp(plan, today: StudioDay.add(plan.startDay, 27)))
        XCTAssertTrue(StudioBalanceLevel.offersStepUp(plan, today: StudioDay.add(plan.startDay, 28)))
        let later = StudioDay.add(plan.startDay, 28)
        let waited = StudioBalanceLevel.postponed(plan, today: later)
        XCTAssertFalse(StudioBalanceLevel.offersStepUp(waited, today: StudioDay.add(later, 27)))
        XCTAssertTrue(StudioBalanceLevel.offersStepUp(waited, today: StudioDay.add(later, 28)))
        for _ in 0..<3 { plan = StudioBalanceLevel.steppedUp(plan, today: later) }
        XCTAssertEqual(plan.setup.balanceLevel, 4)
        XCTAssertFalse(StudioBalanceLevel.offersStepUp(plan, today: StudioDay.add(later, 400)))
        XCTAssertEqual(StudioBalanceLevel.steppedUp(plan, today: later).setup.balanceLevel, 4)
    }

    /// A step-up in week 5 leaves weeks 1 to 4 as they were trained; from week 5 on the blocks carry the new level.
    func testAStepUpKeepsTheWeeksBehindTheWearer() throws {
        let plan = try golferPlan()
        let today = StudioDay.add(plan.startDay, 28)
        let up = StudioBalanceLevel.steppedUp(plan, today: today)
        func balance(_ p: StudioPlan, _ w: Int) -> [StudioSession] { p.week(w).filter { $0.reasons.contains(.balance) } }
        for w in 0..<4 { XCTAssertEqual(balance(up, w), balance(plan, w), "week \(w + 1) changed") }
        XCTAssertNotEqual(balance(up, 4), balance(plan, 4))
        // A step-up before the start changes every week, one after the end none.
        let early = StudioBalanceLevel.steppedUp(plan, today: StudioDay.add(plan.startDay, -3))
        XCTAssertNotEqual(balance(early, 0), balance(plan, 0))
        let late = StudioBalanceLevel.steppedUp(plan, today: StudioDay.add(plan.startDay, plan.totalWeeks * 7 + 3))
        for w in 0..<plan.totalWeeks { XCTAssertEqual(balance(late, w), balance(plan, w)) }
    }

    func testNoOfferWithoutBalanceWork() throws {
        let r = StudioPersonaBankTests.personas.first { $0.id == "beginner" }!.request
        let plan = try XCTUnwrap(PlanSolver.solve(r, catalog: PlanSolverTests.library).first).plan
        XCTAssertFalse(StudioBalanceLevel.offersStepUp(plan, today: StudioDay.add(plan.startDay, 100)))
    }

    func testEachLevelChangesOnlyTheBalanceMovesAndKeepsTheLength() throws {
        let plan = try golferPlan()
        let before = plan.phases.flatMap(\.template)
        var current = plan
        for level in 2...4 {
            current = StudioBalanceLevel.steppedUp(current, today: plan.startDay)
            let after = current.phases.flatMap(\.template)
            XCTAssertEqual(after.map(\.id), before.map(\.id))
            for (a, b) in zip(before, after) {
                if a.reasons.contains(.balance) {
                    XCTAssertEqual(a.weekday, b.weekday)
                    XCTAssertLessThanOrEqual(b.minutes, StudioConstants.balanceMinutes.upperBound)
                } else {
                    XCTAssertEqual(a, b, "a session other than balance changed")
                }
            }
            let drills = balanceDrills(current)
            let moves = drills.filter { StudioBalanceLevel.balanceMoves.contains($0.key ?? "") }
            XCTAssertFalse(moves.isEmpty)
            XCTAssertTrue(moves.allSatisfy { $0.cue == (level == 4 ? "eyes" : "one-hand") }, "level \(level)")
            let strength = drills.filter { !StudioBalanceLevel.balanceMoves.contains($0.key ?? "") && $0.key != nil }
            XCTAssertTrue(strength.allSatisfy { $0.cue == nil })
            let holds = drills.filter { StudioBalanceLevel.holds.contains($0.key ?? "") }
            XCTAssertTrue(holds.allSatisfy { $0.seconds == (level >= 3 ? 90 : 60) }, "level \(level)")
        }
    }

    func testAPlanAtALevelKeepsTheHardRules() throws {
        let plan = StudioBalanceLevel.steppedUp(StudioBalanceLevel.steppedUp(try golferPlan(), today: "2027-02-01"),
                                                today: "2027-03-01")
        let r = StudioPersonaBankTests.personas.first { $0.id == "golfer68" }!.request
        let context = ValidationContext(catalogue: PlanSolverTests.library, limits: r.limits, spared: r.setup.spare,
                                        profile: r.profile, age: r.age, today: r.today)
        let repaired = PlanValidator.validate(plan, context: context).findings.filter { $0.severity == .repaired }
        XCTAssertEqual(repaired, [], "a stepped-up plan must not need the validator")
    }

    func testOldDrillsAndSetupsDecode() throws {
        let drill = try JSONDecoder().decode(StudioDrill.self, from: Data(#"{"key":"tandem-stand","seconds":60,"perSide":false,"rounds":1}"#.utf8))
        XCTAssertNil(drill.cue)
        let encoded = String(data: try JSONEncoder().encode(drill), encoding: .utf8)!
        XCTAssertFalse(encoded.contains("cue"), "a drill without a cue encodes as before")
    }
}
