import XCTest
@testable import StrandTraining

/// Lifted volume counts external load only, and one-sided sets count both sides.
final class WorkVolumeTests: XCTestCase {
    private func set(_ weight: Double?, reps: Int? = nil, left: Int? = nil, right: Int? = nil) -> NativeWorkoutSet {
        NativeWorkoutSet(index: 0, weightKg: weight, reps: reps, leftReps: left, rightReps: right,
                         isCompleted: true)
    }

    private func workout(_ exercises: [NativeWorkoutExercise]) -> NativeWorkout {
        let start = Int(TrainingBlockState.date("2026-11-10")?.timeIntervalSince1970 ?? 0) + 12 * 3_600
        return NativeWorkout(id: UUID(), title: "W", startedAt: start, endedAt: start + 3_600,
                             plannedDay: "2026-11-10", routineIds: [], exercises: exercises, tracker: nil)
    }

    private var assistedPullUp: NativeWorkoutExercise {
        NativeWorkoutExercise(exerciseId: "assisted-pull-up", sets: [set(30, reps: 8)],
                              equipmentSnapshot: EquipmentSnapshot(loadSemantics: .assistance))
    }

    private var splitSquat: NativeWorkoutExercise {
        NativeWorkoutExercise(exerciseId: "split-squat", sets: [set(20, left: 10, right: 10)],
                              equipmentSnapshot: EquipmentSnapshot(loadSemantics: .perImplement))
    }

    func testSummaryLeavesAssistanceOut() {
        let summary = NativeWorkoutEngine.summary(for: workout([assistedPullUp, splitSquat]))
        XCTAssertEqual(summary.loadedVolumeKg, 400)
    }

    func testBlockReportCountsBothSidesAndLeavesAssistanceUnpriced() {
        let assisted = TrainingExercise(id: "assisted-pull-up", title: "Assisted Pull-up", mode: .assistedBodyweight)
        let split = TrainingExercise(id: "split-squat", title: "Split Squat", mode: .weightReps)
        let run = TrainingBlockRun(programId: UUID(), startedOn: "2026-11-09", endedOn: nil, weeks: 4,
                                   outcome: .running)
        let report = BlockReport.make(run: run, workouts: [workout([assistedPullUp, splitSquat])],
                                      exercises: [assisted.id: assisted, split.id: split],
                                      sessionsPerWeek: nil, today: "2026-11-12")
        XCTAssertEqual(report.workSets, 2)
        XCTAssertEqual(report.loadKg, 400)
        XCTAssertEqual(report.unpricedWorkSets, 1)
    }
}
