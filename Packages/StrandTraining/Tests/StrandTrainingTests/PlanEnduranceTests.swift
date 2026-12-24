import XCTest
@testable import StrandTraining

/// Strength and endurance in one week, the minimum (L5 of the 2026-12-08 decisions): strength days keep off the run
/// plan's days, a leg-heavy session keeps clear of the two days before a key run, a moved session stays where the
/// wearer put it, and a remaining clash is said, not fixed by changing the run plan.
final class PlanEnduranceTests: XCTestCase {

    private var library: [TrainingExercise] { TrainingStarterCatalog.exercises + BundledExerciseCatalog.exercises }

    private func request(days: Int, emphasis: TrainingEmphasis = .balanced) -> PlanRequest {
        PlanRequest(daysPerWeek: days, equipment: Set(library.flatMap(\.equipmentIds)), experience: .intermediate,
                    emphasis: emphasis, minutesPerSession: 60, weightStepKg: 2.5)
    }

    func testWithoutRunsTheWeekIsTheUsualOne() {
        for days in 2...6 {
            XCTAssertEqual(PlanBuilder.weekShape(request(days: days)).map(\.weekday), PlanBuilder.weekdays(for: days))
        }
    }

    func testStrengthDaysKeepOffTheRuns() {
        var r = request(days: 3)
        r.endurance = [.monday: false, .wednesday: true, .saturday: false]
        let days = Set(PlanBuilder.weekShape(r).map(\.weekday))
        XCTAssertTrue(days.isDisjoint(with: r.endurance.keys))
    }

    func testALegDayKeepsClearOfTheTwoDaysBeforeAKeyRun() {
        var r = request(days: 4)
        r.endurance = [.sunday: true, .wednesday: false]
        let templates = PlanBuilder.split(days: 4, emphasis: .balanced)
        let shape = PlanBuilder.weekShape(r)
        for (template, day) in zip(templates, shape.map(\.weekday)) where PlanBuilder.leansOnLegs(template) {
            XCTAssertNotEqual(day, .friday)
            XCTAssertNotEqual(day, .saturday)
        }
        let draft = PlanBuilder.draft(r, exercises: library, now: 0)
        XCTAssertFalse(draft.notes.contains(.legsBeforeKeyRun))
        XCTAssertTrue(Set(draft.program.schedule.keys).isDisjoint(with: r.endurance.keys))
    }

    func testAMovedSessionStaysAndAClashIsSaid() {
        var r = request(days: 4)
        let templates = PlanBuilder.split(days: 4, emphasis: .balanced)
        guard let legs = templates.firstIndex(where: PlanBuilder.leansOnLegs) else { return XCTFail("a lower day") }
        var chosen: [TrainingWeekday] = [.monday, .tuesday, .thursday, .friday]
        chosen[legs] = .saturday
        r.weekdays = chosen
        r.endurance = [.sunday: true]
        XCTAssertEqual(PlanBuilder.weekShape(r).map(\.weekday), chosen)
        XCTAssertTrue(PlanBuilder.draft(r, exercises: library, now: 0).notes.contains(.legsBeforeKeyRun))
    }

    func testTheMovedDaysAreRemembered() {
        var r = request(days: 3)
        r.weekdays = [.tuesday, .thursday, .saturday]
        let draft = PlanBuilder.draft(r, exercises: library, now: 0)
        var program = draft.program
        program.origin.board = PlanBoardMemory.of(r, draft: draft)
        XCTAssertEqual(PlanBoardMemory.request(for: program, spare: [], equipment: [], fallbackStepKg: 2.5).weekdays,
                       r.weekdays)
    }

    func testTheRunPlanNamesItsKeyRunsAndWalksAreNeverKey() {
        func day(_ d: String, _ source: PlannedDay.Source, _ intent: PlannedDay.Intent, _ title: String,
                 _ status: PlannedDay.Status = .planned) -> PlannedDay {
            PlannedDay(id: d + title, day: d, source: source, intent: intent, title: title, status: status,
                       createdAt: 0, updatedAt: 0)
        }
        // 2026-12-07 is a Monday.
        let days = PlanEndurance.days([
            day("2026-12-08", .runPlan, .easy, "easy"), day("2026-12-10", .runPlan, .hard, "intervals"),
            day("2026-12-13", .runPlan, .easy, "long"), day("2026-12-12", .walkPlan, .hard, "walk"),
            day("2026-12-09", .runPlan, .hard, "skipped", .skipped)])
        XCTAssertEqual(days, [.tuesday: false, .thursday: true, .sunday: true, .saturday: false])
    }
}
