import XCTest
@testable import StrandImport

/// How a CSV cell becomes a number: decimal commas from European exports, thousands groups, units,
/// and nothing that is not a finite reading.
final class CSVNumberParsingTests: XCTestCase {
    private func number(_ cell: String) -> Double? { ["v": cell].double("v") }

    func testDecimalCommaIsADecimal() {
        XCTAssertEqual(number("2,5"), 2.5)
        XCTAssertEqual(number("62,5"), 62.5)
        XCTAssertEqual(number("62,5 kg"), 62.5)
        XCTAssertEqual(number("0,500"), 0.5)
        XCTAssertEqual(number("1.234,5"), 1234.5)
    }

    func testThousandsSeparatorsStillRead() {
        XCTAssertEqual(number("1,234"), 1234)
        XCTAssertEqual(number("1,980.0"), 1980)
        XCTAssertEqual(number("1,234,567"), 1_234_567)
        XCTAssertEqual(number("62 ms"), 62)
        XCTAssertEqual(number("-3.5"), -3.5)
    }

    func testNonFiniteIsNotANumber() {
        XCTAssertNil(number("nan"))
        XCTAssertNil(number("NaN"))
        XCTAssertNil(number("inf"))
        XCTAssertNil(number("-infinity"))
        XCTAssertNil(number("1e999"))
    }
}
