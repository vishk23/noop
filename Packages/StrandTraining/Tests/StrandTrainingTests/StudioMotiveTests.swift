import XCTest
@testable import StrandTraining

/// Reasons and their weekly rotation (round 2 C.P2.6).
final class StudioMotiveTests: XCTestCase {

    func testPickingKeepsThreeOnceAndOwnWordsAreCut() {
        XCTAssertEqual(StudioMotive.picked([.sleep, .sleep, .energy, .stairs, .race]), [.sleep, .energy, .stairs])
        XCTAssertNil(StudioMotive.ownWhy("   "))
        XCTAssertEqual(StudioMotive.ownWhy(String(repeating: "a", count: 200))?.count, StudioMotive.maxOwnWhy)
        XCTAssertEqual(StudioMotive.sleep.measure, .sleepHours)
        XCTAssertNil(StudioMotive.playWithKids.measure)
        XCTAssertEqual(StudioMotive.knees.group, .health)
    }

    func testRotationNeverRepeatsAndBringsEachBackWithinFourWeeks() {
        let motives: [StudioMotive] = [.sleep, .energy, .stairs]
        var history: [StudioMotiveRotation.Shown] = []
        var day = "2026-01-05"
        var shown: [StudioMotive?] = []
        for _ in 0..<16 {
            guard case .some(let m) = StudioMotiveRotation.next(motives: motives, hasOwnWhy: false, history: history)
            else { return XCTFail("a reason every week") }
            // The wearer opens and keeps only the sleep line, so it scores best.
            history = StudioMotiveRotation.record(.init(motive: m, week: day, opened: m == .sleep, kept: m == .sleep),
                                                  in: history)
            shown.append(m)
            day = StudioDay.add(day, 7)
        }
        for (a, b) in zip(shown, shown.dropFirst()) { XCTAssertNotEqual(a, b, "never twice in a row") }
        for option in [StudioMotive?.some(.sleep), .some(.energy), .some(.stairs)] {
            let weeks = shown.indices.filter { shown[$0] == option }
            XCTAssertFalse(weeks.isEmpty)
            for (a, b) in zip(weeks, weeks.dropFirst()) { XCTAssertLessThanOrEqual(b - a, StudioMotiveRotation.maxGapWeeks + 1) }
        }
        XCTAssertGreaterThan(shown.filter { $0 == .sleep }.count, shown.filter { $0 == .energy }.count)
        // The wearer's own words take a turn like any reason.
        guard case .some(let first) = StudioMotiveRotation.next(motives: [.sleep], hasOwnWhy: true,
                                                                 history: [.init(motive: .sleep, week: "2026-01-05")])
        else { return XCTFail() }
        XCTAssertNil(first)
        XCTAssertEqual(StudioMotiveRotation.decode(StudioMotiveRotation.encode(history)), history)
    }

    func testOneOrNoReason() {
        XCTAssertNil(StudioMotiveRotation.next(motives: [], hasOwnWhy: false, history: []))
        guard case .some(let only) = StudioMotiveRotation.next(motives: [.race], hasOwnWhy: false, history: []) else {
            return XCTFail()
        }
        XCTAssertEqual(only, .race)
    }

    func testOldPlansDecodeWithoutReasons() throws {
        let plan = StudioPlan(title: "T", goals: StudioGoalStack([StudioGoal(id: "h", kind: .health)]),
                              availability: StudioAvailability(days: []), setup: StudioSetup(), startDay: "2026-01-05",
                              phases: [], createdAt: 0)
        let data = try JSONEncoder().encode(plan)
        let back = try JSONDecoder().decode(StudioPlan.self, from: data)
        XCTAssertNil(back.motives)
        var withReasons = plan
        withReasons.motives = [.sleep]
        withReasons.ownWhy = "For my kids"
        let again = try JSONDecoder().decode(StudioPlan.self, from: JSONEncoder().encode(withReasons))
        XCTAssertEqual(again.motives, [.sleep])
        XCTAssertEqual(again.ownWhy, "For my kids")
    }
}

/// Reasons per plan and measured reason lines (S47).
final class StudioMotiveRound3Tests: XCTestCase {
    func testEachPlanKeepsItsOwnRotation() {
        var history: [StudioMotiveRotation.Shown] = []
        history = StudioMotiveRotation.record(.init(motive: .energy, week: "2026-03-02", planId: "a"), in: history)
        history = StudioMotiveRotation.record(.init(motive: .sleep, week: "2026-03-02", planId: "b"), in: history)
        XCTAssertEqual(StudioMotiveRotation.history(of: "a", in: history).map(\.motive), [.energy])
        XCTAssertEqual(StudioMotiveRotation.history(of: "b", in: history).map(\.motive), [.sleep])
        XCTAssertTrue(StudioMotiveRotation.history(of: "c", in: history).isEmpty)
    }

    func testAReadingNamesAChangeOnlyAboveTheNoise() throws {
        let sleep = try XCTUnwrap(StudioMotiveReading.make(.sleepHours, now: 7 + 10.0 / 60, start: 6 + 45.0 / 60))
        XCTAssertEqual(try XCTUnwrap(sleep.change), 25.0 / 60, accuracy: 1e-9)
        XCTAssertNil(StudioMotiveReading.make(.sleepHours, now: 7, start: 6.95)?.change)
        XCTAssertNil(StudioMotiveReading.make(.stressScore, now: 40, start: nil)?.change)
        XCTAssertNil(StudioMotiveReading.make(.stressScore, now: nil, start: 40))
        XCTAssertNil(StudioMotiveReading.weekMean([7, 8]))
        XCTAssertEqual(StudioMotiveReading.weekMean([7, 8, 9]), 8)
    }
}
