import XCTest
@testable import StrandTraining

/// The between-sets rules the phone's logger and the Watch's own session share: set names, the guarded
/// unseen completion, rest start and length, pause and resume of the timer, unilateral layout, and the
/// weight display conversion.
final class WorkoutStepRulesTests: XCTestCase {
    private func draft(_ exercises: [NativeWorkoutExercise]) -> WorkoutDraft {
        var d = WorkoutDraft(title: "Push", startedAt: 1_000, plannedDay: "1970-01-01", exercises: exercises)
        d.cursor = ActiveExerciseCursor(exerciseId: exercises.first?.id, setId: nil)
        return d
    }

    // MARK: Labels

    func testLabelsNumberWorkingSetsPastWarmupsAndLeaveSegmentsUnnumbered() {
        let origin = NativeWorkoutSet(index: 1, weightKg: 60, reps: 8)
        let sets = [
            NativeWorkoutSet(index: 0, phase: .warmup, weightKg: 40, reps: 8),
            origin,
            NativeWorkoutSet(index: 2, intensifier: .dropSet, weightKg: 50, reps: 8, parentSetId: origin.id),
            NativeWorkoutSet(index: 3, intensifier: .restPause, weightKg: 50, reps: 4, parentSetId: origin.id),
            NativeWorkoutSet(index: 4, weightKg: 60, reps: 8),
        ]
        XCTAssertEqual((0..<5).map { WorkoutSetLabel.of($0, in: sets) },
                       [.warmup, .working(1), .dropSet, .restPause, .working(2)])
        XCTAssertEqual(WorkoutSetLabel.of(9, in: sets), .working(10))
    }

    // MARK: Unseen completion and rest adjustment

    func testUnseenCompletionNeedsTheNextOpenSetWithItsNumbers() {
        let bench = NativeWorkoutExercise(exerciseId: "bench", sets: [
            NativeWorkoutSet(index: 0, weightKg: 60, reps: 8),
            NativeWorkoutSet(index: 1, weightKg: nil, reps: 8),
        ])
        var d = draft([bench])
        let modes: [String: TrainingMeasurementMode] = ["bench": .weightReps]
        let first = bench.sets[0].id
        XCTAssertNotNil(NativeWorkoutEngine.setToComplete(in: d, sessionId: d.id, setId: first, modes: modes))
        XCTAssertNil(NativeWorkoutEngine.setToComplete(in: d, sessionId: UUID(), setId: first, modes: modes))
        XCTAssertNil(NativeWorkoutEngine.setToComplete(in: d, sessionId: d.id, setId: bench.sets[1].id, modes: modes))
        d.exercises[0].sets[0].isCompleted = true
        // The second set is next now, but has no weight.
        XCTAssertNil(NativeWorkoutEngine.setToComplete(in: d, sessionId: d.id, setId: bench.sets[1].id, modes: modes))
        d.state = .paused
        XCTAssertNil(NativeWorkoutEngine.setToComplete(in: d, sessionId: d.id, setId: first, modes: modes))
    }

    func testRestAdjustmentAppliesOnlyToTheTimerItWasMeantFor() {
        var d = draft([NativeWorkoutExercise(exerciseId: "bench", sets: [NativeWorkoutSet(index: 0)])])
        d.timer = WorkoutTimerState(kind: .rest, startedAtTs: 100, endsAtTs: 220)
        XCTAssertTrue(NativeWorkoutEngine.canApplyRestAdjustment(to: d, sessionId: d.id, expectedEnd: 220, seconds: 15))
        XCTAssertTrue(NativeWorkoutEngine.canApplyRestAdjustment(to: d, sessionId: d.id, expectedEnd: 220, seconds: 0))
        XCTAssertFalse(NativeWorkoutEngine.canApplyRestAdjustment(to: d, sessionId: d.id, expectedEnd: 221, seconds: 15))
        XCTAssertFalse(NativeWorkoutEngine.canApplyRestAdjustment(to: d, sessionId: d.id, expectedEnd: 220, seconds: 30))
        d.timer?.kind = .timedSet
        XCTAssertFalse(NativeWorkoutEngine.canApplyRestAdjustment(to: d, sessionId: d.id, expectedEnd: 220, seconds: 15))
    }

    // MARK: Rest

    func testRestStartsWithTheExerciseRestAndTheWarmupRestForWarmups() {
        let ex = NativeWorkoutExercise(exerciseId: "squat", sets: [
            NativeWorkoutSet(index: 0, phase: .warmup, isCompleted: true),
            NativeWorkoutSet(index: 1, isCompleted: true),
        ], restSeconds: 180, warmupRestSeconds: 60)
        let d = draft([ex])
        let warm = NativeWorkoutEngine.restTimer(afterSet: 0, ofExercise: 0, in: d, restPauseSeconds: 20, now: 500)
        XCTAssertEqual(warm?.endsAtTs, 560)
        XCTAssertEqual(warm?.kind, .rest)
        let work = NativeWorkoutEngine.restTimer(afterSet: 1, ofExercise: 0, in: d, restPauseSeconds: 20, now: 500)
        XCTAssertEqual(work?.endsAtTs, 680)
        XCTAssertEqual(work?.setId, ex.sets[1].id)
    }

    func testRestPauseSegmentRestsTheRestPauseLength() {
        let origin = NativeWorkoutSet(index: 0, isCompleted: true)
        let ex = NativeWorkoutExercise(exerciseId: "press", sets: [
            origin,
            NativeWorkoutSet(index: 1, intensifier: .restPause, isCompleted: true, parentSetId: origin.id),
        ], restSeconds: 120)
        let timer = NativeWorkoutEngine.restTimer(afterSet: 1, ofExercise: 0, in: draft([ex]), restPauseSeconds: 20, now: 0)
        XCTAssertEqual(timer?.kind, .restPause)
        XCTAssertEqual(timer?.endsAtTs, 20)
    }

    func testSupersetRestsOnlyAfterTheWholeRound() {
        let group = UUID()
        let a = NativeWorkoutExercise(exerciseId: "a", sets: [NativeWorkoutSet(index: 0, isCompleted: true),
                                                              NativeWorkoutSet(index: 1)], supersetId: group)
        let b = NativeWorkoutExercise(exerciseId: "b", sets: [NativeWorkoutSet(index: 0),
                                                              NativeWorkoutSet(index: 1)], supersetId: group)
        var d = draft([a, b])
        XCTAssertNil(NativeWorkoutEngine.restTimer(afterSet: 0, ofExercise: 0, in: d, restPauseSeconds: 20, now: 0))
        d.exercises[1].sets[0].isCompleted = true
        XCTAssertNotNil(NativeWorkoutEngine.restTimer(afterSet: 0, ofExercise: 1, in: d, restPauseSeconds: 20, now: 0))
    }

    func testZeroRestStartsNoTimer() {
        let ex = NativeWorkoutExercise(exerciseId: "curl", sets: [NativeWorkoutSet(index: 0, isCompleted: true)],
                                       restSeconds: 0)
        XCTAssertNil(NativeWorkoutEngine.restTimer(afterSet: 0, ofExercise: 0, in: draft([ex]), restPauseSeconds: 20, now: 0))
    }

    // MARK: Pause

    func testPauseTakesTheRunningTimerAlongAndResumeBringsItBack() {
        var d = draft([NativeWorkoutExercise(exerciseId: "bench", sets: [NativeWorkoutSet(index: 0)])])
        d.timer = WorkoutTimerState(kind: .rest, startedAtTs: 100, endsAtTs: 220)
        XCTAssertTrue(NativeWorkoutEngine.pauseWorkout(&d, now: 160))
        XCTAssertEqual(d.state, .paused)
        XCTAssertEqual(d.timer?.pausedRemainingSeconds, 60)
        XCTAssertEqual(d.pauseIntervals, [WorkoutPauseInterval(startedAtTs: 160)])
        XCTAssertFalse(NativeWorkoutEngine.pauseWorkout(&d, now: 170), "pausing twice changes nothing")
        XCTAssertTrue(NativeWorkoutEngine.resumeWorkout(&d, now: 400))
        XCTAssertEqual(d.state, .active)
        XCTAssertEqual(d.timer?.endsAtTs, 460)
        XCTAssertNil(d.timer?.pausedRemainingSeconds)
        XCTAssertEqual(d.pauseIntervals, [WorkoutPauseInterval(startedAtTs: 160, endedAtTs: 400)])
    }

    func testResumeLeavesATimerPausedByHandPaused() {
        var d = draft([NativeWorkoutExercise(exerciseId: "bench", sets: [NativeWorkoutSet(index: 0)])])
        d.timer = WorkoutTimerState(kind: .rest, startedAtTs: 100, endsAtTs: 220, pausedRemainingSeconds: 50)
        XCTAssertFalse(NativeWorkoutEngine.pauseWorkout(&d, now: 160))
        XCTAssertFalse(NativeWorkoutEngine.resumeWorkout(&d, now: 400))
        XCTAssertEqual(d.timer?.pausedRemainingSeconds, 50)
    }

    // MARK: Unilateral

    func testUnilateralSetsSplitASharedCountIntoBothSides() {
        var d = draft([NativeWorkoutExercise(exerciseId: "lunge", sets: [NativeWorkoutSet(index: 0, reps: 10)]),
                       NativeWorkoutExercise(exerciseId: "bench", sets: [NativeWorkoutSet(index: 0, reps: 8)])])
        let defs = ["lunge": TrainingExercise(id: "lunge", title: "Lunge", mode: .weightReps, isUnilateral: true),
                    "bench": TrainingExercise(id: "bench", title: "Bench", mode: .weightReps)]
        NativeWorkoutEngine.normalizeUnilateralSets(in: &d, definitions: defs)
        XCTAssertEqual(d.exercises[0].sets[0].leftReps, 10)
        XCTAssertEqual(d.exercises[0].sets[0].rightReps, 10)
        XCTAssertNil(d.exercises[0].sets[0].reps)
        XCTAssertEqual(d.exercises[1].sets[0].reps, 8)
    }

    // MARK: Weight display

    func testWeightRoundTripsThroughOneConstant() {
        let kg = TrainingWeightDisplay.kilograms(fromDisplay: 225, pounds: true)
        XCTAssertEqual(TrainingWeightDisplay.display(fromKilograms: kg, pounds: true), 225, accuracy: 1e-9)
        XCTAssertEqual(TrainingWeightDisplay.display(fromKilograms: 60, pounds: false), 60)
        XCTAssertEqual(TrainingWeightDisplay.snapped(220.46, step: 5), 220)
        XCTAssertEqual(TrainingWeightDisplay.trim(62.5), "62.5")
        XCTAssertEqual(TrainingWeightDisplay.trim(60), "60")
        XCTAssertEqual(TrainingWeightDisplay.trim(12.25), "12.25")
        XCTAssertTrue(TrainingWeightDisplay.isPounds("lb"))
        XCTAssertFalse(TrainingWeightDisplay.isPounds("kg"))
    }
}
