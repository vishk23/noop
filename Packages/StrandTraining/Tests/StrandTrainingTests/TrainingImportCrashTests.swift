import XCTest
@testable import StrandTraining

final class TrainingImportCrashTests: XCTestCase {
    /// Absurd numbers in a broken or hostile file are skipped, never a crash.
    func testAbsurdNumbersDoNotCrash() throws {
        let csv = """
        Date,Workout Name,Exercise Name,Weight,Reps,Duration
        2026-09-12 18:00,Push,Plank,,1e300,
        2026-09-12 18:00,Push,Plank,,,1e300
        2026-09-12 18:00,Push,Plank,,,99999999999999999h 99999999999999999
        2026-09-12 18:00,Push,Plank,,,9223372036854775807
        2026-09-12 18:00,Push,Plank,,,9223372036854775807
        2026-09-12 18:00,Push,Plank,,,1:9223372036854775807:00
        2026-09-12 18:00,Push,Plank,,5,60
        """
        let result = try TrainingCSVImporter.parse(Data(csv.utf8), format: .strong)
        XCTAssertEqual(result.workouts.count, 1)
        XCTAssertGreaterThanOrEqual(result.workouts[0].endedAt, result.workouts[0].startedAt)
    }

    /// The estimate of a session with an absurd prescription saturates instead of overflowing.
    func testSessionEstimateSaturates() {
        let set = RoutineSetPlan(repsMin: Int.max, repsMax: Int.max)
        XCTAssertGreaterThan(SessionEstimate.workSeconds(set), 0)
        let entry = RoutineExercise(exerciseId: "x", sets: [set, set, RoutineSetPlan(targetDurationS: Int.max)],
                                    restSeconds: Int.max)
        XCTAssertGreaterThan(SessionEstimate.seconds(entry), 0)
        let routine = TrainingRoutine(title: "R", exercises: [entry, entry])
        XCTAssertGreaterThan(SessionEstimate.seconds(routine), 0)
    }

    /// A number written as text in an OpenGym plan is a finite number or nothing.
    func testOpenGymTextNumbersAreFinite() {
        XCTAssertNil(OpenGymPlanImporter.double("inf"))
        XCTAssertNil(OpenGymPlanImporter.double("nan"))
        XCTAssertNil(OpenGymPlanImporter.positiveDouble("1e400"))
        XCTAssertEqual(OpenGymPlanImporter.double("62,5"), 62.5)
    }
}
