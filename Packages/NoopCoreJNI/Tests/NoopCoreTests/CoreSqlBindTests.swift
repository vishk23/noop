import Foundation
import GRDB
import XCTest
@testable import NoopCore

/// An argument the host sends for a statement binds as the kind of number it arrived as.
final class CoreSqlBindTests: XCTestCase {
    private func bound(_ json: String) throws -> DatabaseValue {
        let parsed = try JSONSerialization.jsonObject(with: Data("[\(json)]".utf8)) as? [Any]
        return CoreSql.databaseValue(try XCTUnwrap(parsed?.first))
    }

    func testAnIntegerAbove2To53KeepsEveryDigit() throws {
        let big: Int64 = 9_007_199_254_740_993   // 2^53 + 1: a Double rounds it to 2^53
        XCTAssertEqual(try bound("\(big)"), big.databaseValue)
        XCTAssertEqual(try bound("\(Int64.max)"), Int64.max.databaseValue)
        XCTAssertEqual(try bound("-\(big)"), (-big).databaseValue)
    }

    func testOrdinaryValuesBindAsBefore() throws {
        XCTAssertEqual(try bound("42"), 42.databaseValue)
        XCTAssertEqual(try bound("3.0"), 3.databaseValue, "a whole real still crosses as an integer")
        XCTAssertEqual(try bound("1.5"), 1.5.databaseValue)
        XCTAssertEqual(try bound("null"), .null)
        XCTAssertEqual(try bound("true"), 1.databaseValue)
    }
}
