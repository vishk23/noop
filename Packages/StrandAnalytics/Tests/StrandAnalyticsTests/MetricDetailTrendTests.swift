import XCTest
@testable import StrandAnalytics

final class MetricDetailTrendTests: XCTestCase {
    private let day = 86_400.0
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func series(_ values: [Double]) -> [(date: Date, value: Double)] {
        values.enumerated().map { (now.addingTimeInterval(-Double(values.count - 1 - $0.offset) * day), $0.element) }
    }

    func testRollingMeanNeedsThreeReadingsAndDropsOldOnes() {
        let m = MetricDetailTrend.rollingMean(series([10, 20, 30, 40, 50, 60, 70, 80, 90]))
        XCTAssertEqual(m.count, 7)
        XCTAssertEqual(m.first?.value ?? 0, 20, accuracy: 1e-9)          // 10, 20, 30
        XCTAssertEqual(m.last?.value ?? 0, 60, accuracy: 1e-9)           // 30 ... 90, seven days
    }

    func testDirectionRoseFellAndSteady() {
        let rising = series((0..<30).map { 50 + Double($0) })
        XCTAssertEqual(MetricDetailTrend.direction(rising, now: now), .rose)
        XCTAssertEqual(MetricDetailTrend.direction(series(rising.map(\.value).reversed()), now: now), .fell)
        let wobble = series((0..<30).map { $0 % 2 == 0 ? 50 : 60 })
        XCTAssertEqual(MetricDetailTrend.direction(wobble, now: now), .steady)
        XCTAssertNil(MetricDetailTrend.direction(series([50, 51, 52]), now: now))
    }

    func testNormalRangeOnlyWhenTrustedAndCentredOnBaseline() {
        XCTAssertNil(MetricDetailTrend.normalRange(history: [50, 52, 48], cfg: Baselines.hrvCfg))
        let steady: [Double?] = (0..<40).map { $0 % 2 == 0 ? 48 : 52 }
        let r = MetricDetailTrend.normalRange(history: steady, cfg: Baselines.hrvCfg)
        XCTAssertNotNil(r)
        if let r { XCTAssertTrue(r.contains(50)); XCTAssertLessThan(r.lowerBound, 48); XCTAssertGreaterThan(r.upperBound, 52) }
    }
}

final class MetricDetailRangeVerdictTests: XCTestCase {
    func testVerdictAgainstTheWindowSpread() {
        let window: [Double] = [40, 42, 44, 46, 48, 50, 52]   // mean 46, sd about 4.3
        XCTAssertEqual(MetricDetailTrend.rangeVerdict(latest: 52, window: window), .above)
        XCTAssertEqual(MetricDetailTrend.rangeVerdict(latest: 40, window: window), .below)
        XCTAssertEqual(MetricDetailTrend.rangeVerdict(latest: 47, window: window), .inRange)
    }

    func testNeedsAWeekAndSomeSpread() {
        XCTAssertNil(MetricDetailTrend.rangeVerdict(latest: 50, window: [40, 42, 44, 46, 48, 50]))
        XCTAssertNil(MetricDetailTrend.rangeVerdict(latest: 50, window: Array(repeating: 45, count: 7)))
    }
}
