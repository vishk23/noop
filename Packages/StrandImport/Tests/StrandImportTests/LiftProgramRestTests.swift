import XCTest
@testable import StrandImport

/// A program sheet's rest cell, as people write it: seconds by default, minutes when it says so.
final class LiftProgramRestTests: XCTestCase {
    private func rest(_ cell: String) throws -> Int? {
        let csv = "Exercise,Rest\nSquat,\"\(cell)\"\n"
        return try LiftProgramSheetImporter.parse(data: Data(csv.utf8)).programs[0].lines[0].restSec
    }

    func testRestReadsSecondsAndMinutes() throws {
        let cases: [(String, Int)] = [
            ("90", 90), ("90s", 90), ("90 sec", 90), ("2 min", 120), ("2m", 120),
            ("1:30", 90), ("1.5 min", 90), ("1,5 min", 90), ("90-120", 90),
        ]
        for (cell, seconds) in cases {
            XCTAssertEqual(try rest(cell), seconds, "\(cell)")
        }
    }
}
