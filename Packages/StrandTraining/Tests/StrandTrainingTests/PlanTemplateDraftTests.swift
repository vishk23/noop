import XCTest
@testable import StrandTraining

/// A ready-made programme on the board (Q4 of the 2026-12-08 decisions): its shape stays, a spared part swaps an
/// exercise for a gentler one of the same movement, a swap on the board is kept.
final class PlanTemplateDraftTests: XCTestCase {

    private var library: [TrainingExercise] { TrainingStarterCatalog.exercises + BundledExerciseCatalog.exercises }

    private func fiveByFive() -> (program: TrainingProgram, routines: [TrainingRoutine]) {
        TrainingProgramCatalog.templates(exercises: library).first { $0.id == "stronglifts-5x5" }!.make(0, 2.5)
    }

    func testWithNothingMarkedTheProgrammeIsUnchanged() {
        let made = fiveByFive()
        let draft = PlanBuilder.draft(template: made, request: PlanRequest(), exercises: library)
        XCTAssertEqual(draft.routines, made.routines)
        XCTAssertEqual(draft.reasons, [:])
    }

    func testASparedKneeSwapsTheSquatButKeepsTheShape() {
        let made = fiveByFive()
        var request = PlanRequest()
        request.spare = [.knee]
        let draft = PlanBuilder.draft(template: made, request: request, exercises: library)
        XCTAssertEqual(draft.routines.map { $0.exercises.count }, made.routines.map { $0.exercises.count })
        let first = draft.routines[0].exercises[0]
        XCTAssertNotEqual(first.exerciseId, "noop:back-squat")
        XCTAssertEqual(draft.reasons[first.id], .spares(.knee))
        XCTAssertEqual(first.sets, made.routines[0].exercises[0].sets, "sets and reps stay the programme's")
    }

    func testASwapOnTheBoardIsKept() {
        let made = fiveByFive()
        let entry = made.routines[0].exercises[1]
        let slot = PlanBuilder.draft(template: made, request: PlanRequest(), exercises: library).slots[entry.id]!
        var request = PlanRequest()
        request.pins = [PlanPin(pattern: slot.pattern, occurrence: slot.occurrence, exerciseId: "noop:dumbbell-bench-press")]
        let draft = PlanBuilder.draft(template: made, request: request, exercises: library)
        if library.contains(where: { $0.id == "noop:dumbbell-bench-press" }) {
            XCTAssertEqual(draft.routines[0].exercises[1].exerciseId, "noop:dumbbell-bench-press")
            XCTAssertEqual(draft.reasons[entry.id], .chosen)
        }
    }

    func testAProgrammeSkipsTheWeekCardAndOffersOnlyBodyAndDays() {
        let path = PlanIntake.path(.init(), fromTemplate: true)
        XCTAssertFalse(path.cards.contains(.week))
        XCTAssertEqual(PlanIntake.levers(detailed: true, fromTemplate: true), [.body, .days])
        XCTAssertTrue(PlanIntake.turnsIntoOwnPlan(.days))
        XCTAssertFalse(PlanIntake.turnsIntoOwnPlan(.body))
    }

    func testWithoutALogTheGoalCardAsksForExperience() {
        XCTAssertTrue(PlanIntake.path(.init()).asksExperience)
        let known = PlanIntake.Known(experience: ExperienceCheck.Suggestion(experience: .advanced, regularWeeks: 120))
        XCTAssertFalse(PlanIntake.path(known).asksExperience)
    }

    func testMissingEquipmentIsNamed() {
        let t = TrainingProgramCatalog.templates(exercises: library).first { $0.id == "stronglifts-5x5" }!
        XCTAssertEqual(t.missingEquipment(available: ["dumbbell"]), ["barbell", "bench", "squat-rack"])
        XCTAssertEqual(t.missingEquipment(available: []), [])
    }
}
