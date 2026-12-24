import XCTest
@testable import StrandAnalytics

/// The two questions Trends asks of `TrendWindow`, each answered in one place so every reader (the iPhone's
/// chart chip, its change summary, and Android through the core) gets the same figure:
/// - `TrendWindow.halves`: a chart card's chip, the later half of the shown points against the earlier
///   half, split at the middle of the points' own dates;
/// - `WhatChanged.change`: a measure over `span` days against the `span` days before.
final class TrendWindowReadersTests: XCTestCase {

    private static let utc: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Readings on day offsets from 2026-11-01, as the chart parses its stored day strings (UTC midnight).
    private func points(_ pairs: [(Int, Double)]) -> [(key: Date, value: Double)] {
        let origin = Self.utc.date(from: "2026-11-01")!
        return pairs.map { (key: origin.addingTimeInterval(Double($0.0) * 86_400), value: $0.1) }
    }

    // MARK: halves

    func testFewPointsHaveNoChip() {
        XCTAssertNil(TrendWindow.halves(of: []))
        XCTAssertNil(TrendWindow.halves(of: points([(0, 50)])))
        XCTAssertNil(TrendWindow.halves(of: points([(0, 50), (0, 60)])), "one day has no halves")
        XCTAssertNil(TrendWindow.halves(of: points([(0, 50), (1, 60)])), "a half of one reading is no mean")
    }

    /// The case the count-split got wrong: a month whose earlier half holds one reading. Split by count, the
    /// newest stretch is compared with itself; split by date, the earlier half is too thin and there is no chip.
    func testUnevenCoverageHasNoChip() {
        let series = points([(0, 40)] + (20...30).map { ($0, 60 + Double($0 - 20)) })
        XCTAssertNil(TrendWindow.halves(of: series))
    }

    /// A gap in the middle: the halves are the stretches either side of the middle date, not the first and
    /// second half of the readings (which would put a 50 among the later ones and report 7.5).
    func testAGapSplitsByDateNotByCount() throws {
        let moved = try XCTUnwrap(TrendWindow.halves(of: points([(0, 50), (1, 50), (2, 50), (3, 50),
                                                                 (7, 60), (8, 60), (9, 60)])))
        XCTAssertEqual(moved.beforeMean, 50)
        XCTAssertEqual(moved.nowMean, 60)
        XCTAssertEqual(moved.beforeCount, 4)
        XCTAssertEqual(moved.nowCount, 3)
        XCTAssertEqual(moved.absolute, 10)
    }

    func testAFlatSeriesDidNotMove() throws {
        let moved = try XCTUnwrap(TrendWindow.halves(of: points((0...9).map { ($0, 50) })))
        XCTAssertEqual(moved.absolute, 0)
        XCTAssertEqual(moved.relative, 0)
    }

    func testARisingSeriesMovesByTheDifferenceOfTheHalvesMeans() throws {
        let moved = try XCTUnwrap(TrendWindow.halves(of: points((0...9).map { ($0, 50 + Double($0)) })))
        XCTAssertEqual(moved.beforeMean, 52)
        XCTAssertEqual(moved.nowMean, 57)
        XCTAssertEqual(moved.absolute, 5)
    }

    /// The order the points arrive in does not matter: the middle comes from their dates.
    func testUnorderedPointsGiveTheSameAnswer() {
        let ordered = points((0...9).map { ($0, 50 + Double($0)) })
        XCTAssertEqual(TrendWindow.halves(of: ordered.reversed()), TrendWindow.halves(of: ordered))
    }

    // MARK: span against the span before

    private func days(_ pairs: [(String, Double)]) -> [(day: String, value: Double)] {
        pairs.map { (day: $0.0, value: $0.1) }
    }

    func testASpanIsComparedWithTheSpanBeforeIt() throws {
        // Today 2026-11-15, span 7: now is 11-09...11-15, before is 11-02...11-08; 11-01 lies outside both.
        let series = days([("2026-11-01", 0)] + (2...8).map { (String(format: "2026-11-%02d", $0), 50) }
                          + (9...15).map { (String(format: "2026-11-%02d", $0), 60) })
        let moved = try XCTUnwrap(WhatChanged.change(series: series, span: 7, today: "2026-11-15"))
        XCTAssertEqual(moved.beforeMean, 50)
        XCTAssertEqual(moved.nowMean, 60)
        XCTAssertEqual(moved.beforeCount, 7)
        XCTAssertEqual(moved.nowCount, 7)
        XCTAssertEqual(try XCTUnwrap(moved.relative), 0.2, accuracy: 0.000_001)
    }

    /// The coverage rule: a 30-day span needs ten readings in each half.
    func testAThinSpanHasNoChange() {
        let series = days((1...9).map { (String(format: "2026-10-%02d", $0), 50) }
                          + (1...30).map { (String(format: "2026-11-%02d", $0), 60) })
        XCTAssertNil(WhatChanged.change(series: series, span: 30, today: "2026-11-30"))
    }

    /// The summary's row and this answer are one computation, so its verdict and a tile reading the change
    /// cannot disagree.
    func testTheSummaryRowReadsTheSameChange() throws {
        let series = days((2...15).map { (String(format: "2026-11-%02d", $0), $0 > 8 ? 75 : 50) })
        let measure = WhatChanged.measures.first { $0.key == "hrv" }!
        let row = try XCTUnwrap(WhatChanged.row(measure, series: series, span: 7, today: "2026-11-15"))
        let moved = try XCTUnwrap(WhatChanged.change(series: series, span: 7, today: "2026-11-15"))
        XCTAssertEqual(row.beforeMean, moved.beforeMean)
        XCTAssertEqual(row.nowMean, moved.nowMean)
        XCTAssertEqual(row.change, moved.relative)
    }

    func testABadDayKeyHasNoChange() {
        XCTAssertNil(WhatChanged.change(series: days([("2026-11-01", 1)]), span: 7, today: "not a day"))
        XCTAssertNil(WhatChanged.change(series: days([("2026-11-01", 1)]), span: 0, today: "2026-11-15"))
    }
}
