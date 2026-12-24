import XCTest
@testable import StrandTraining

/// Sessions that take turns (5×5, Greyskull): the next training day holds the next session, a missed one included.
final class TrainingRotationTests: XCTestCase {

    private let a = UUID(), b = UUID(), program = UUID()

    private func rotation(lastDone: UUID?, on day: String?, today: String) -> TrainingRotation {
        TrainingRotation(programId: program, routineIds: [a, b], trainingDays: [.monday, .wednesday, .friday],
                         lastDone: lastDone, lastDoneDay: day, today: today)
    }

    // 2026-12-07 is a Monday.
    func testTheWeekRunsABAThenBAB() {
        let r = rotation(lastDone: nil, on: nil, today: "2026-12-07")
        let days = ["2026-12-07", "2026-12-09", "2026-12-11", "2026-12-14", "2026-12-16", "2026-12-18"]
        XCTAssertEqual(days.map { r.routine(on: $0) }, [a, b, a, b, a, b])
        XCTAssertNil(r.routine(on: "2026-12-08"), "a rest day keeps its weekly schedule")
    }

    func testAMissedSessionComesNext() {
        // A done on Monday, Wednesday missed, today is Friday: B is due today, not A.
        let r = rotation(lastDone: a, on: "2026-12-07", today: "2026-12-11")
        XCTAssertEqual(r.routine(on: "2026-12-11"), b)
        XCTAssertEqual(r.routine(on: "2026-12-14"), a)
        XCTAssertEqual(r.routine(on: "2026-12-07"), a, "the logged day shows what was done")
        XCTAssertNil(r.routine(on: "2026-12-09"), "a missed day in the past is left alone")
    }

    func testTheSessionDoneTodayStaysAndTheNextMovesOn() {
        let r = rotation(lastDone: b, on: "2026-12-09", today: "2026-12-09")
        XCTAssertEqual(r.routine(on: "2026-12-09"), b)
        XCTAssertEqual(r.routine(on: "2026-12-11"), a)
    }

    func testThePlanResolverAsksTheRotation() {
        let routineA = TrainingRoutine(id: a, title: "A", exercises: [])
        let routineB = TrainingRoutine(id: b, title: "B", exercises: [])
        let plan = TrainingPlan(routines: [routineA, routineB],
                                schedule: [.monday: [a], .wednesday: [b], .friday: [a]],
                                rotations: [rotation(lastDone: a, on: "2026-12-07", today: "2026-12-11")])
        XCTAssertEqual(plan.effectiveRoutineIds(day: "2026-12-11", weekday: .friday), [b])
        let rest = TrainingPlan(routines: plan.routines, schedule: plan.schedule,
                                overrides: [TrainingDayOverride(day: "2026-12-11", isRest: true)],
                                rotations: plan.rotations)
        XCTAssertEqual(rest.effectiveRoutineIds(day: "2026-12-11", weekday: .friday), [], "a day's own change wins")
    }

    func testThePublishedProgrammesCarryTheirOrder() {
        let library = TrainingStarterCatalog.exercises + BundledExerciseCatalog.exercises
        for id in ["stronglifts-5x5", "greyskull-lp"] {
            let made = TrainingProgramCatalog.templates(exercises: library).first { $0.id == id }!.make(0, 2.5)
            XCTAssertEqual(made.program.origin.rotation, made.routines.map(\.id), id)
            let logged = [(day: "2026-12-07", routineIds: [made.routines[0].id])]
            let r = TrainingRotation.of(made.program, logged: logged, today: "2026-12-11")
            XCTAssertEqual(r?.routine(on: "2026-12-11"), made.routines[1].id, id)
        }
    }

    func testAnOriginWithoutARotationStillDecodes() throws {
        let origin = try JSONDecoder().decode(TrainingProgramOrigin.self, from: Data(#"{"kind":"published","name":"X"}"#.utf8))
        XCTAssertNil(origin.rotation)
    }
}
