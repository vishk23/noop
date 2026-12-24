import XCTest
import StrandAnalytics
@testable import NoopCore

/// Android's correlations through the core's one rule (Q53).
final class CoreStatsTests: XCTestCase {
    func testOneFamilyAnswersPerItemWithTheRule() {
        let days = (1...30).map { String(format: "2026-11-%02d", $0) }
        let a = days.enumerated().map { [$0.element, Double($0.offset)] as [Any] }
        let b = days.enumerated().map { [$0.element, Double($0.offset) * 2 + (($0.offset % 3) == 0 ? 1 : 0)] as [Any] }
        let noise = days.enumerated().map { [$0.element, Double(($0.offset * 7) % 5)] as [Any] }
        let out = CoreStats.correlate(["items": [["a": a, "b": b], ["a": a, "b": noise], ["xy": [[1, 2]]]]])
        XCTAssertEqual(out.count, 3)
        XCTAssertEqual(out[0]?.clear, true)
        XCTAssertEqual(out[0]?.n, 30)
        XCTAssertEqual(out[1]?.clear, false)
        XCTAssertNil(out[2], "one pair cannot be correlated")
    }
}
