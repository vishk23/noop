import XCTest
@testable import NoopCore

/// Android's Compare reading (`compare.read`): gaps break lines, shared days are counted, the shift pairs later days.
final class CoreCompareTests: XCTestCase {
    func testAGapOfThreeDaysStartsANewRunAndTheShiftReadsTheNextDay() {
        let a: [(day: String, value: Double)] = [("2026-01-01", 1), ("2026-01-02", 2), ("2026-01-06", 3)]
        let b: [(day: String, value: Double)] = [("2026-01-02", 5), ("2026-01-03", 6)]
        let same = CoreCompare.output(titles: ["A", "B"], rows: [a, b], shift: .sameDay, phrase: "the last month")
        XCTAssertEqual(same.runs[0], [0, 0, 1])
        XCTAssertNotNil(same.gapNote)
        XCTAssertEqual(same.pairs.first?.n, 1)
        XCTAssertEqual(same.pairs.first?.verdict, "tooFew")
        let shifted = CoreCompare.output(titles: ["A", "B"], rows: [a, b], shift: .oneDay, phrase: "the last month")
        XCTAssertEqual(shifted.pairs.first?.n, 2, "A on the 1st and 2nd meets B on the 2nd and 3rd")
        XCTAssertTrue(shifted.offersShift)
        // The scatter's dots are the paired days; a pairing too thin to read draws no fit line.
        XCTAssertEqual(shifted.pairs.first?.points, [[1, 5], [2, 6]])
        XCTAssertEqual(shifted.pairs.first?.showsFitLine, false)
        XCTAssertNil(shifted.pairs.first?.fit, "no line is drawn, so none is sent")
        // The fit runs from the lowest to the highest a through the least-squares line.
        XCTAssertEqual(CoreCompare.fitLine([(1, 2), (2, 4), (3, 6)]), [1, 2, 3, 6])
        XCTAssertNil(CoreCompare.fitLine([(1, 2), (1, 4)]))
    }
}
