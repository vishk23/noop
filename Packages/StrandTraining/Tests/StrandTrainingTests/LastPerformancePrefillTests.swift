import XCTest
@testable import StrandTraining

final class LastPerformancePrefillTests: XCTestCase {
    private func history(_ sets: [NativeWorkoutSet], exercise: String) -> NativeWorkout {
        NativeWorkout(id: UUID(), title: "Old", startedAt: 100, endedAt: 200, plannedDay: "1970-01-01",
                      routineIds: [], exercises: [.init(exerciseId: exercise, sets: sets)], tracker: nil)
    }

    /// A starter routine leaves the weight blank, so the last session's weight is offered.
    func testStarterRoutineTakesTheLastWeight() throws {
        let routine = try XCTUnwrap(TrainingStarterCatalog.starterRoutines(now: 0).first)
        let squat = try XCTUnwrap(routine.exercises.first)
        XCTAssertTrue(squat.sets.allSatisfy { $0.targetWeightKg == nil },
                      "a starter routine prescribes no weight of its own")
        var draft = NativeWorkoutEngine.draft(title: "A", day: "1970-01-02", startTs: 300, routines: [routine])
        let old = history([
            .init(index: 0, phase: .warmup, weightKg: 40, reps: 8, isCompleted: true),
            .init(index: 1, weightKg: 100, reps: 8, isCompleted: true),
            .init(index: 2, weightKg: 100, reps: 8, isCompleted: true),
        ], exercise: squat.exerciseId)
        NativeWorkoutEngine.prefillLastPerformance(&draft, history: [old])
        XCTAssertEqual(draft.exercises[0].sets.map(\.weightKg), [40, 100, 100])
    }

    /// Sets are paired warm-up with warm-up and work with work, not by position.
    func testPrefillPairsSetsByPhase() {
        let old = history([
            .init(index: 0, phase: .warmup, weightKg: 20, reps: 10, isCompleted: true),
            .init(index: 1, phase: .warmup, weightKg: 40, reps: 5, isCompleted: true),
            .init(index: 2, weightKg: 80, reps: 8, isCompleted: true),
            .init(index: 3, weightKg: 80, reps: 7, isCompleted: true),
        ], exercise: "press")
        var draft = WorkoutDraft(title: "New", startedAt: 300, plannedDay: "1970-01-02", exercises: [
            .init(exerciseId: "press", sets: [
                .init(index: 0, phase: .warmup),
                .init(index: 1),
                .init(index: 2),
                .init(index: 3),
            ])])
        NativeWorkoutEngine.prefillLastPerformance(&draft, history: [old])
        XCTAssertEqual(draft.exercises[0].sets.map(\.weightKg), [20, 80, 80, nil])
        XCTAssertEqual(draft.exercises[0].sets.map(\.reps), [10, 8, 7, nil])
    }
}
