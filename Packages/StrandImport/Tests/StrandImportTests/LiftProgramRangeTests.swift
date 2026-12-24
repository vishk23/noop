import XCTest
@testable import StrandImport

/// Ranges and sets-by-reps cells, which almost every training plan contains.
final class LiftProgramRangeTests: XCTestCase {
    private func line(_ csv: String) throws -> ImportedProgramLine {
        try LiftProgramSheetImporter.parse(data: Data(csv.utf8)).programs[0].lines[0]
    }

    /// A range keeps its lower bound: the program holds one target, and the bottom of the range is
    /// what the plan asks for at least.
    func testARangeKeepsItsLowerBound() throws {
        let row = try line("Exercise,Sets,Reps,Weight,Rest\nSquat,3,8-10,60-70,90-120\n")
        XCTAssertEqual(row.targetReps, 8)
        XCTAssertEqual(row.targetWeightKg, 60)
        XCTAssertEqual(row.restSec, 90)
        XCTAssertEqual(try line("Exercise,Reps\nSquat,8 – 10\n").targetReps, 8)
        XCTAssertEqual(try line("Exercise,Reps\nSquat,8 to 10\n").targetReps, 8)
    }

    /// "3x8" is three sets of eight, in either column.
    func testSetsByRepsIsSplit() throws {
        let inReps = try line("Exercise,Sets,Reps\nSquat,,3x8\n")
        XCTAssertEqual(inReps.targetSets, 3)
        XCTAssertEqual(inReps.targetReps, 8)
        let inSets = try line("Exercise,Sets,Reps\nSquat,4 × 6-8,\n")
        XCTAssertEqual(inSets.targetSets, 4)
        XCTAssertEqual(inSets.targetReps, 6)
        let both = try line("Exercise,Sets,Reps\nSquat,5,3X10\n")
        XCTAssertEqual(both.targetSets, 5, "an explicit sets cell wins")
        XCTAssertEqual(both.targetReps, 10)
    }

    func testSingleNumbersStillRead() {
        XCTAssertEqual(LiftProgramSheetImporter.doubleFrom("40,5 kg"), 40.5)
        XCTAssertEqual(LiftProgramSheetImporter.doubleFrom("-10"), -10)
        XCTAssertEqual(LiftProgramSheetImporter.doubleFrom("2 min"), 2)
        XCTAssertNil(LiftProgramSheetImporter.doubleFrom("kg"))
    }
}
