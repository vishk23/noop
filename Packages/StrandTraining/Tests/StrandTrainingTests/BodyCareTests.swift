import XCTest
@testable import StrandTraining

/// "Go easy on my knee" (Q73).
final class BodyCareTests: XCTestCase {
    func testMarksEndOnTheirDayAndReplacePerPart() {
        var marks = BodyCare.setting([], .init(part: .knee, until: "2026-12-07"))
        marks = BodyCare.setting(marks, .init(part: .knee, until: nil))
        marks = BodyCare.setting(marks, .init(part: .shoulder, until: "2026-12-01"))
        XCTAssertEqual(marks.count, 2)
        XCTAssertEqual(BodyCare.active(marks, today: "2026-12-01").map(\.part), [.knee, .shoulder])
        XCTAssertEqual(BodyCare.active(marks, today: "2026-12-02").map(\.part), [.knee], "an end day is the last spared")
        XCTAssertEqual(BodyCare.decode(BodyCare.encode(marks)), marks)
        XCTAssertTrue(BodyCare.decode("nonsense").isEmpty)
    }

    func testAPartSparesTheExercisesThatWorkItAndHoldsTheStepPlans() {
        let knee = [BodyCare.Mark(part: .knee, until: nil)]
        XCTAssertTrue(BodyCare.spares(primaryMuscle: "quadriceps", secondary: ["glutes"], active: knee))
        XCTAssertFalse(BodyCare.spares(primaryMuscle: "chest", secondary: ["triceps"], active: knee))
        XCTAssertTrue(BodyCare.holdsSteps(knee))
        XCTAssertFalse(BodyCare.holdsSteps([.init(part: .shoulder, until: nil)]))
    }

    func testTwoPainfulSessionsInTwoWeeksSuggestACheck() {
        XCTAssertTrue(BodyCare.suggestCheck(painfulDays: ["2026-11-20", "2026-12-01"], today: "2026-12-02"))
        XCTAssertFalse(BodyCare.suggestCheck(painfulDays: ["2026-11-10", "2026-12-01"], today: "2026-12-02"))
        XCTAssertFalse(BodyCare.suggestCheck(painfulDays: ["2026-12-01"], today: "2026-12-02"))
    }
}

/// Swapping an exercise in a session (Q29), the one rule both platforms use.
final class ReplaceExerciseTests: XCTestCase {
    private let squat = TrainingExercise(id: "squat", title: "Squat", mode: .weightReps, equipmentIds: ["barbell"])
    private let press = TrainingExercise(id: "legpress", title: "Leg press", mode: .weightReps, equipmentIds: ["machine"])

    private func draft(completed: Bool) -> WorkoutDraft {
        var d = WorkoutDraft(title: "Legs", startedAt: 1, plannedDay: "1970-01-01", exercises: [])
        NativeWorkoutEngine.addExercise(squat.id, to: &d, sets: [NativeWorkoutSet(index: 0, weightKg: 60, reps: 5,
                                                                               isCompleted: completed)],
                                        definition: squat)
        return d
    }

    func testNothingLoggedSwapsInPlace() {
        var d = draft(completed: false)
        NativeWorkoutEngine.replaceExercise(d.exercises[0].id, with: press, in: &d)
        XCTAssertEqual(d.exercises.map(\.exerciseId), ["legpress"])
    }

    func testALoggedEntryStaysAndTheReplacementFollows() {
        var d = draft(completed: true)
        NativeWorkoutEngine.replaceExercise(d.exercises[0].id, with: press, in: &d)
        XCTAssertEqual(d.exercises.map(\.exerciseId), ["squat", "legpress"])
    }
}
