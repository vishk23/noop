import XCTest
@testable import StrandImport

/// A dotted date is the day-first European form ("03.04.2026" is 3 April); slashes keep the US
/// month-first default.
final class LabMarkerDottedDateTests: XCTestCase {
    func testDottedDateIsDayFirst() {
        XCTAssertEqual(LabMarkerCsvImport.canonicalDay("03.04.2026"), "2026-04-03")
        XCTAssertEqual(LabMarkerCsvImport.canonicalDay("3.4.2026 08:30"), "2026-04-03")
        XCTAssertEqual(LabMarkerCsvImport.canonicalDay("15.01.2026"), "2026-01-15")
        XCTAssertNil(LabMarkerCsvImport.canonicalDay("01.15.2026"))
    }

    func testSlashedDateKeepsItsRules() {
        XCTAssertEqual(LabMarkerCsvImport.canonicalDay("03/04/2026"), "2026-03-04")
        XCTAssertEqual(LabMarkerCsvImport.canonicalDay("15/01/2026"), "2026-01-15")
    }
}
