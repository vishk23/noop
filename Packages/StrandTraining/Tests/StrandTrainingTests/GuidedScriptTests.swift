import XCTest
@testable import StrandTraining

final class GuidedScriptTests: XCTestCase {

    private let runner = AthleteProfile(criticalSpeed: StudioEstimate(value: 4.0, basis: .personal),
                                        maxHeartRate: StudioEstimate(value: 190, basis: .personal),
                                        restingHeartRate: StudioEstimate(value: 50, basis: .measured),
                                        computedFor: "2026-12-10")

    private func session(_ content: StudioContent, family: PlannedDay.Family = .running) -> StudioSession {
        StudioSession(id: "s", family: family, effort: .hard, title: "S", weekday: .tuesday, minutes: 60,
                      content: content)
    }

    /// 10 min warm-up, 6 x (3 min hard / recover until heart rate below 120, at most 3 min), 10 min cool-down.
    private var intervals: StudioSession {
        session(.endurance(StudioEndurance(steps: [
            StudioStep(id: "wu", role: .warmup, length: .seconds(600), target: .effort(.easy)),
            StudioStep(id: "set", role: .work, length: .open, children: [
                StudioStep(id: "on", role: .work, length: .seconds(180), target: .effort(.hard)),
                StudioStep(id: "off", role: .recover, length: .untilHeartRateBelow(bpm: 120, maxSeconds: 180)),
            ], repeats: 6),
            StudioStep(id: "cd", role: .cooldown, length: .seconds(600)),
        ])))
    }

    func testIntervalSessionIsUnrolledInOrderWithItsCues() {
        let steps = GuidedScript.make(session: intervals, profile: runner)
        XCTAssertEqual(steps.count, 15)
        XCTAssertEqual(steps.map(\.index), Array(0..<15))
        XCTAssertEqual(steps[0].role, .warmup)
        XCTAssertEqual(steps[0].startCue, .start)
        XCTAssertEqual(steps[0].effort, .easy)
        for i in stride(from: 1, through: 11, by: 2) {
            XCTAssertEqual(steps[i].role, .work)
            XCTAssertEqual(steps[i].haptic, .long)
            XCTAssertEqual(steps[i].startCue, i == 11 ? .lastOne : .next)
            XCTAssertEqual(steps[i].paceBand, 217...238)     // 1.05 to 1.15 x critical speed
            XCTAssertEqual(steps[i + 1].role, .recover)
            XCTAssertEqual(steps[i + 1].haptic, .double)
            XCTAssertEqual(steps[i + 1].startCue, .recoverUntilHeartRate)
            XCTAssertEqual(steps[i + 1].length, .untilHeartRateBelow(bpm: 120, maxSeconds: 180))
        }
        XCTAssertEqual(steps[13].role, .cooldown)
        XCTAssertEqual(steps[13].effort, .recovery, "an untargeted cool-down is very easy")
        XCTAssertNil(steps[13].paceBand)
        XCTAssertEqual(steps[14].startCue, .done)
        XCTAssertEqual(steps[14].haptic, .triple)
        XCTAssertEqual(steps[14].length, .seconds(0))
    }

    func testIntervalMarksAndDuration() {
        let steps = GuidedScript.make(session: intervals, profile: runner)
        let marks = GuidedScript.marks(for: steps)
        XCTAssertEqual(marks.filter { $0.cue == .halfway }.map(\.stepIndex), [0, 13])
        XCTAssertEqual(marks.first { $0.stepIndex == 0 }?.atSecond, 300)
        let lastSeconds = marks.filter { $0.cue == .tenSecondsLeft }
        XCTAssertEqual(lastSeconds.map(\.stepIndex), [1, 3, 5, 7, 9, 11])
        XCTAssertTrue(lastSeconds.allSatisfy { $0.atSecond == 170 })
        let d = GuidedScript.duration(of: steps)
        XCTAssertEqual(d.seconds, 600 + 6 * 180 + 6 * 180 + 600)
        XCTAssertTrue(d.includesCaps)
        XCTAssertEqual(d.untimedSteps, 0)
    }

    func testWithoutAProfileTheScriptCarriesOnlyWhatIsKnown() {
        let bare = GuidedScript.make(session: intervals, profile: nil)
        XCTAssertNil(bare[1].paceBand)
        XCTAssertNil(bare[1].heartRateBand)
        XCTAssertEqual(bare[1].effort, .hard)
        let population = GuidedScript.make(session: intervals, profile: nil, populationMaxHeartRate: 180)
        XCTAssertEqual(population[1].heartRateBand, 162...180)   // zone 5 of 180
    }

    func testNestedGroupsSayLastOneOncePerFinalRepeat() {
        let pyramid = session(.endurance(StudioEndurance(steps: [
            StudioStep(role: .work, length: .open, children: [
                StudioStep(role: .work, length: .seconds(60)),
                StudioStep(role: .recover, length: .seconds(60)),
                StudioStep(role: .work, length: .seconds(30)),
                StudioStep(role: .recover, length: .seconds(60)),
            ], repeats: 3),
        ])))
        let steps = GuidedScript.make(session: pyramid, profile: nil)
        XCTAssertEqual(steps.count, 13)
        XCTAssertEqual(steps.filter { $0.startCue == .lastOne }.map(\.index), [8])
    }

    func testSupersetRestsOnlyAfterTheRound() {
        let s = session(.strength(StudioStrength(exercises: [
            StudioExercise(id: "a", exerciseId: "noop:bench-press", sets: Array(repeating: StudioSet(repsMin: 8), count: 3),
                           restSeconds: 90, supersetGroup: 1),
            StudioExercise(id: "b", exerciseId: "noop:barbell-row", sets: Array(repeating: StudioSet(repsMin: 8), count: 3),
                           restSeconds: 60, supersetGroup: 1),
            StudioExercise(id: "c", exerciseId: "noop:plank", sets: [StudioSet(durationS: 45), StudioSet(durationS: 45)],
                           restSeconds: 120),
        ])), family: .strength)
        let steps = GuidedScript.make(session: s, profile: nil)
        let shape = steps.map { $0.role == .recover ? "rest\($0.length)" : "\($0.exerciseId ?? "end")#\($0.setIndex ?? -1)" }
        XCTAssertEqual(shape, [
            "noop:bench-press#0", "noop:barbell-row#0", "rest\(StudioStepLength.seconds(60))",
            "noop:bench-press#1", "noop:barbell-row#1", "rest\(StudioStepLength.seconds(60))",
            "noop:bench-press#2", "noop:barbell-row#2", "rest\(StudioStepLength.seconds(60))",
            "noop:plank#0", "rest\(StudioStepLength.seconds(120))", "noop:plank#1", "end#-1",
        ])
        XCTAssertEqual(steps[0].startCue, .start)
        XCTAssertEqual(steps[1].startCue, .nextExercise)
        XCTAssertEqual(steps[3].startCue, .nextExercise)
        XCTAssertEqual(steps[9].startCue, .nextExercise)
        XCTAssertEqual(steps[9].length, .seconds(45))
        XCTAssertEqual(steps[11].startCue, .restOver)
        XCTAssertEqual(steps[2].haptic, .double)
    }

    func testThreeExerciseStrengthSession() {
        let s = session(.strength(StudioStrength(exercises: [
            StudioExercise(id: "sq", exerciseId: "noop:barbell-back-squat", sets: [
                StudioSet(kind: .warmup, repsMin: 5), StudioSet(repsMin: 5, rir: 2), StudioSet(repsMin: 5, rir: 2),
                StudioSet(repsMin: 5, rir: 2),
            ], restSeconds: 180),
            StudioExercise(id: "bp", exerciseId: "noop:bench-press", sets: Array(repeating: StudioSet(repsMin: 8),
                                                                                    count: 3), restSeconds: 120),
            StudioExercise(id: "cu", exerciseId: "noop:biceps-curl", sets: Array(repeating: StudioSet(repsMin: 12),
                                                                                    count: 2), restSeconds: 0),
        ])), family: .strength)
        let steps = GuidedScript.make(session: s, profile: nil)
        XCTAssertEqual(steps.count, 4 + 4 + 3 + 3 + 2 + 1)
        let squat = steps.filter { $0.exerciseId == "noop:barbell-back-squat" }
        XCTAssertEqual(squat.map(\.setIndex), [0, 1, 2, 3], "the warm-up set is a step")
        XCTAssertEqual(squat.map(\.startCue), [.start, .restOver, .restOver, .restOver])
        XCTAssertTrue(squat.allSatisfy { $0.length == .open && $0.role == .work })
        let curls = steps.filter { $0.exerciseId == "noop:biceps-curl" }
        XCTAssertEqual(curls.map(\.startCue), [.nextExercise, .setReady], "no rest set, so the next set is ready")
        XCTAssertEqual(steps[steps.count - 2].exerciseId, "noop:biceps-curl")
        XCTAssertEqual(steps.last?.startCue, .done)
        XCTAssertEqual(steps.map(\.index), Array(0..<steps.count))
        let d = GuidedScript.duration(of: steps)
        XCTAssertEqual(d.seconds, 4 * 180 + 3 * 120, "the last squat rest leads to the bench")
        XCTAssertEqual(d.untimedSteps, 9)
        XCTAssertFalse(d.includesCaps)
    }

    func testMobilityHasAStepPerDrillSideAndRound() {
        let s = session(.mobility([
            StudioDrill(key: "hip-90-90", seconds: 45, perSide: true, rounds: 2),
            StudioDrill(exerciseId: "noop:cat-cow", seconds: 60),
        ]), family: .mobility)
        let steps = GuidedScript.make(session: s, profile: nil)
        XCTAssertEqual(steps.count, 6)
        XCTAssertEqual(steps.prefix(4).map(\.exerciseId), Array(repeating: "hip-90-90", count: 4))
        XCTAssertEqual(steps.prefix(4).map(\.setIndex), [0, 1, 2, 3])
        XCTAssertEqual(steps[4].exerciseId, "noop:cat-cow")
        XCTAssertEqual(steps.map(\.startCue), [.start, .next, .next, .next, .nextExercise, .done])
        XCTAssertEqual(GuidedScript.duration(of: steps).seconds, 4 * 45 + 60)
    }

    func testSessionsWithoutContentGiveNoScript() {
        XCTAssertEqual(GuidedScript.make(session: session(.rest), profile: runner), [])
        XCTAssertEqual(GuidedScript.make(session: session(.fixed), profile: runner), [])
        XCTAssertEqual(GuidedScript.make(session: session(.endurance(StudioEndurance(steps: []))), profile: runner), [])
        XCTAssertEqual(GuidedScript.make(session: session(.mobility([])), profile: runner), [])
        let noSets = StudioStrength(exercises: [StudioExercise(exerciseId: "noop:bench-press", sets: [])])
        XCTAssertEqual(GuidedScript.make(session: session(.strength(noSets)), profile: runner), [])
    }
}
