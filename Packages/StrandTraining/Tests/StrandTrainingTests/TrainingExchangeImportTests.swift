import XCTest
@testable import StrandTraining

final class TrainingExchangeImportTests: XCTestCase {
    /// The library the app hands in carries the same title more than once (the bundled catalogue alone
    /// has several); the import must still run and match the row to the first of them.
    func testDuplicateLibraryTitlesDoNotStopTheImport() throws {
        let first = TrainingExercise(id: "catalog:a", title: "Lever Chest Press", mode: .weightReps)
        let second = TrainingExercise(id: "catalog:b", title: "Lever chest press", mode: .weightReps)
        let csv = """
        Date,Workout Name,Exercise Name,Weight,Reps
        2026-09-12 18:00,Push,Lever Chest Press,40,10
        """
        let result = try TrainingCSVImporter.parse(Data(csv.utf8), format: .strong,
                                                   existingExercises: [first, second])
        XCTAssertEqual(result.workouts.first?.exercises.first?.exerciseId, "catalog:a")
        XCTAssertTrue(result.exercises.isEmpty)
    }

    /// The real bundled catalogue goes in as the app passes it.
    func testBundledCatalogueAsLibraryImports() throws {
        let csv = """
        Date,Workout Name,Exercise Name,Weight,Reps
        2026-09-12 18:00,Push,Bench Press,80,8
        """
        XCTAssertNoThrow(try TrainingCSVImporter.parse(Data(csv.utf8), format: .strong,
                                                       existingExercises: BundledExerciseCatalog.exercises))
    }
}
