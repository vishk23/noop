import XCTest
import NoopCore
import StrandAnalytics

/// Android's Trends asks the core "did it move" (`trends.window.halves`, `trends.window.span`) and must get the
/// answer the iPhone computes for the same readings: the chart chip's `TrendsView.periodChange` and the span
/// comparison the change summary (`WhatChanged.row`) and the Rest badge read. Each case runs the op through
/// `CoreCall.run`, so an op name the dispatcher does not know fails here too.
final class CoreTrendWindowTests: XCTestCase {

    private struct Answer: Decodable, Equatable {
        let beforeMean: Double
        let nowMean: Double
        let beforeCount: Int
        let nowCount: Int
        let absolute: Double
        let relative: Double?
    }

    private func call(_ op: String, _ args: [String: Any]) async throws -> Answer? {
        let json = await CoreCall.run(op, String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self))
        XCTAssertFalse(json.contains("error"), "\(op) answered \(json)")
        if json == "null" { return nil }
        return try JSONDecoder().decode(Answer.self, from: Data(json.utf8))
    }

    private static let utc: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func day(_ offset: Int) -> String {
        Self.utc.string(from: Self.utc.date(from: "2026-11-01")!.addingTimeInterval(Double(offset) * 86_400))
    }

    /// The iPhone's chip, written as `TrendsView.periodChange` computed it before it moved into the package:
    /// the chart's dates parsed from the day strings in UTC, cut at the middle date, the coverage rule over
    /// the days between the first and last reading.
    private func iPhoneChip(_ pts: [(String, Double)]) -> TrendWindowChange? {
        let series = pts.map { (key: Self.utc.date(from: $0.0)!, value: $0.1) }
        let dates = series.map(\.key)
        guard let first = dates.min(), let last = dates.max(), first < last else { return nil }
        let middle = first.addingTimeInterval(last.timeIntervalSince(first) / 2)
        let spanDays = Swift.max(1, Int(last.timeIntervalSince(first) / 86_400))
        return TrendWindow.change(of: series, after: nil, cut: middle,
                                  minimumReadings: TrendWindow.minimumReadings(forSpan: spanDays))
    }

    /// The cases the decision of 2026-11-15 is about.
    private var cases: [(name: String, points: [(String, Double)])] {
        [("few points", [(day(0), 50), (day(1), 60)]),
         ("uneven coverage", [(day(0), 40)] + (20...30).map { (day($0), 60 + Double($0 - 20)) }),
         ("a gap", [0, 1, 2, 3].map { (day($0), 50) } + [7, 8, 9].map { (day($0), 60) }),
         ("flat", (0...9).map { (day($0), 50) }),
         ("rising", (0...29).map { (day($0), 50 + Double($0)) })]
    }

    private func wire(_ pts: [(String, Double)]) -> [[Any]] { pts.map { [$0.0, $0.1] } }

    func testTheChipIsTheIPhoneChip() async throws {
        for c in cases {
            let answer = try await call("trends.window.halves", ["points": wire(c.points)])
            let expected = iPhoneChip(c.points)
            XCTAssertEqual(answer?.absolute, expected?.absolute, c.name)
            XCTAssertEqual(answer?.beforeCount, expected?.beforeCount, c.name)
            XCTAssertEqual(answer?.nowCount, expected?.nowCount, c.name)
        }
        // And the answers themselves, so a change on both sides at once is still caught.
        let gap = try await call("trends.window.halves", ["points": wire(cases[2].points)])
        XCTAssertEqual(gap?.absolute, 10, "split by date, not by count (which would say 7.5)")
        let none = try await call("trends.window.halves", ["points": wire(cases[1].points)])
        XCTAssertNil(none, "an earlier half of one reading has no chip")
        let flat = try await call("trends.window.halves", ["points": wire(cases[3].points)])
        XCTAssertEqual(flat?.absolute, 0)
    }

    /// The span against the span before, as the iPhone's change summary row reads it for the heart tiles.
    func testTheSpanChangeIsTheSummaryRow() async throws {
        let today = day(29)
        let hrv = try XCTUnwrap(WhatChanged.measures.first { $0.key == "hrv" })
        for c in cases {
            for span in [7, 14] {
                let answer = try await call("trends.window.span", ["points": wire(c.points), "span": span, "today": today])
                let row = WhatChanged.row(hrv, series: c.points.map { (day: $0.0, value: $0.1) }, span: span, today: today)
                XCTAssertEqual(answer?.relative, row?.change, "\(c.name), span \(span)")
                XCTAssertEqual(answer?.beforeMean, row?.beforeMean, "\(c.name), span \(span)")
                XCTAssertEqual(answer?.nowMean, row?.nowMean, "\(c.name), span \(span)")
            }
        }
        let rising = try await call("trends.window.span", ["points": wire(cases[4].points), "span": 7, "today": today])
        XCTAssertEqual(rising?.beforeMean, 69)
        XCTAssertEqual(rising?.nowMean, 76)
        XCTAssertEqual(rising?.absolute, 7)
    }

    /// A first reading of zero has a move but no share of it, as `TrendWindowChange.relative` says.
    func testAZeroStartHasNoShare() async throws {
        let pts = (0...9).map { (day($0), $0 < 5 ? 0.0 : 4.0) }
        let answer = try await call("trends.window.halves", ["points": wire(pts)])
        XCTAssertEqual(answer?.absolute, 4)
        XCTAssertNil(answer?.relative)
    }

    /// From three months on Trends draws one mean per calendar week, dated at the week's first reading, the week
    /// starting on the wearer's first weekday. 2026-11-01 is a Sunday.
    func testWeeklyMeansFollowTheFirstWeekday() async throws {
        let pts = (0...9).map { (day($0), Double($0)) }
        struct P: Decodable, Equatable { let day: String; let value: Double }
        func weekly(_ first: Int) async throws -> [P] {
            let json = await CoreCall.run("trends.window.weekly", String(decoding: try JSONSerialization.data(
                withJSONObject: ["points": wire(pts), "firstWeekday": first] as [String: Any]), as: UTF8.self))
            return try JSONDecoder().decode([P].self, from: Data(json.utf8))
        }
        // Monday weeks: Sunday alone, Monday to Sunday, then Monday and Tuesday.
        let monday = try await weekly(2)
        XCTAssertEqual(monday, [P(day: day(0), value: 0), P(day: day(1), value: 4), P(day: day(8), value: 8.5)])
        // Sunday weeks: Sunday to Saturday, then Sunday to Tuesday.
        let sunday = try await weekly(1)
        XCTAssertEqual(sunday, [P(day: day(0), value: 3), P(day: day(7), value: 8)])
    }

    func testMalformedInputHasNoAnswer() async throws {
        let empty = try await call("trends.window.halves", [:])
        XCTAssertNil(empty)
        let badToday = try await call("trends.window.span", ["points": wire(cases[3].points), "span": 7, "today": "x"])
        XCTAssertNil(badToday)
        let noSpan = try await call("trends.window.span", ["points": wire(cases[3].points), "today": day(9)])
        XCTAssertNil(noSpan)
    }
}
