import XCTest
@testable import StrandTraining

/// The test week's "Did the weights fit?" card (W1): a weight clearly off gets a suggestion, a weight close enough
/// gets none, and nothing is written until the wearer takes it.
final class TestWeekCheckTests: XCTestCase {

    private let made = 1_764_547_200   // 2025-12-01 00:00 UTC
    private var madeDay: String { TrainingBlockState.dayKey(Date(timeIntervalSince1970: TimeInterval(made))) }

    private func plan() -> (TrainingProgram, TrainingRoutine) {
        var program = TrainingProgram(title: "Neu", createdAt: made, updatedAt: made)
        let routine = TrainingRoutine(title: "A", exercises: [
            RoutineExercise(exerciseId: "noop:back-squat",
                            sets: (0..<3).map { _ in RoutineSetPlan(phase: .work, repsMin: 6, repsMax: 8) })
        ], programId: program.id)
        program.schedule = [.monday: [routine.id]]
        return (program, routine)
    }

    private func session(_ routine: TrainingRoutine, weight: Double, reps: Int, rir: Double? = nil) -> NativeWorkout {
        let sets = (0..<3).map { NativeWorkoutSet(index: $0, weightKg: weight, reps: reps,
                                                  effort: rir.flatMap { TrainingEffortRating(scale: .rir, value: $0) },
                                                  isCompleted: true) }
        return NativeWorkout(id: UUID(), title: "A", startedAt: made + 3600, endedAt: made + 7200,
                             plannedDay: madeDay, routineIds: [routine.id],
                             exercises: [NativeWorkoutExercise(exerciseId: "noop:back-squat", routineId: routine.id,
                                                               sets: sets)], tracker: nil)
    }

    func testFarTooLightGetsAHeavierWeight() {
        let (program, routine) = plan()
        let found = TestWeekCheck.suggestions(program: program, routines: [routine],
                                              workouts: [session(routine, weight: 50, reps: 15)],
                                              today: madeDay, weightStepKg: 2.5)
        XCTAssertEqual(found.count, 1)
        guard let first = found.first else { return }
        XCTAssertTrue(first.isHeavier)
        XCTAssertEqual(first.loggedKg, 50)
        XCTAssertEqual(first.suggestedKg.truncatingRemainder(dividingBy: 2.5), 0)
    }

    func testFarTooHeavyGetsALighterWeight() {
        let (program, routine) = plan()
        let found = TestWeekCheck.suggestions(program: program, routines: [routine],
                                              workouts: [session(routine, weight: 100, reps: 3, rir: 0)],
                                              today: madeDay, weightStepKg: 2.5)
        XCTAssertEqual(found.first?.isHeavier, false)
    }

    func testAWeightThatFitsGetsNothing() {
        let (program, routine) = plan()
        XCTAssertTrue(TestWeekCheck.suggestions(program: program, routines: [routine],
                                                workouts: [session(routine, weight: 80, reps: 8, rir: 2)],
                                                today: madeDay, weightStepKg: 2.5).isEmpty)
    }

    func testAnAnsweredCardAndAnOldPlanAskNothing() {
        var (program, routine) = plan()
        let workouts = [session(routine, weight: 50, reps: 15)]
        XCTAssertTrue(TestWeekCheck.suggestions(program: program, routines: [routine], workouts: workouts,
                                                today: PlannedWeek.addDays(madeDay, 11), weightStepKg: 2.5).isEmpty)
        program.targets.testWeekAnswered = true
        XCTAssertTrue(TestWeekCheck.suggestions(program: program, routines: [routine], workouts: workouts,
                                                today: madeDay, weightStepKg: 2.5).isEmpty)
    }

    func testTakingWritesTheWorkingSetsOnly() {
        var (program, routine) = plan()
        var withWarmup = routine
        withWarmup.exercises[0].sets.insert(RoutineSetPlan(phase: .warmup, repsMin: 5), at: 0)
        program.schedule = [.monday: [withWarmup.id]]
        let found = TestWeekCheck.suggestions(program: program, routines: [withWarmup],
                                              workouts: [session(withWarmup, weight: 50, reps: 15)],
                                              today: madeDay, weightStepKg: 2.5)
        XCTAssertEqual(found.count, 1)
        guard let first = found.first else { return }
        let taken = TestWeekCheck.taking(found, in: [withWarmup], now: 1)
        let sets = taken[0].exercises[0].sets
        XCTAssertNil(sets[0].targetWeightKg)
        XCTAssertTrue(sets.dropFirst().allSatisfy { $0.targetWeightKg == first.suggestedKg })
    }
}
