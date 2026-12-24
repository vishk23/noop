import XCTest
@testable import StrandTraining

final class ExerciseSwapTests: XCTestCase {
    func ex(_ id: String, _ title: String, _ equipment: [String] = []) -> TrainingExercise {
        TrainingExercise(id: id, title: title, mode: .weightReps, equipmentIds: equipment)
    }

    func testTheSameMovementComesFirstAndAJointReportKeepsOneOut() {
        let bench = ex("bb", "Barbell Bench Press", ["barbell"])
        let db = ex("db", "Dumbbell Bench Press", ["dumbbell"])
        let squat = ex("sq", "Back Squat", ["barbell"])
        let s = ExerciseSwap.suggestions(for: bench, library: [bench, squat, db])
        XCTAssertEqual(s.first?.id, "db")
        XCTAssertFalse(s.contains { $0.id == "sq" })
        XCTAssertTrue(ExerciseSwap.suggestions(for: bench, library: [db], held: ["db"]).isEmpty)
        XCTAssertTrue(ExerciseSwap.suggestions(for: bench, library: [db], equipment: ["barbell"]).isEmpty)
    }

    /// The same exercise under a second id (two catalogues) is no alternative, and is offered at most once.
    func testASecondCopyOfTheSameNameIsNotOffered() {
        let bench = ex("bb", "Barbell Bench Press", ["barbell"])
        let copy = ex("bb-2", "Barbell bench press", ["barbell"])
        let db = ex("db", "Dumbbell Bench Press", ["dumbbell"])
        let db2 = ex("db-2", "Dumbbell Bench Press", ["dumbbell"])
        let s = ExerciseSwap.suggestions(for: bench, library: [bench, copy, db, db2])
        XCTAssertEqual(s.map(\.title), ["Dumbbell Bench Press"])
    }

    func testReportsHoldForTwoWeeksAndRecurringOnesAreNoticed() {
        var r: [ExerciseSwap.PainReport] = []
        r = ExerciseSwap.report("bb", on: "2026-11-20", to: r)
        XCTAssertEqual(ExerciseSwap.held(r, today: "2026-12-01"), ["bb"])
        XCTAssertEqual(ExerciseSwap.held(r, today: "2026-12-04"), [])
        XCTAssertFalse(ExerciseSwap.recurring("bb", in: r, today: "2026-12-01"))
        r = ExerciseSwap.report("bb", on: "2026-12-01", to: r)
        XCTAssertTrue(ExerciseSwap.recurring("bb", in: r, today: "2026-12-01"))
        XCTAssertEqual(ExerciseSwap.decode(ExerciseSwap.encode(r)), r)
    }
}
