import XCTest
@testable import StrandAnalytics

/// Trends' "What changed" as both phones show it: the rows, their order, the measure the summary names and
/// the span's word, all from one resolver.
final class WhatChangedTests: XCTestCase {

    private let today = "2026-11-15"

    /// `before` on each of the seven days up to the cut (2026-11-08), `now` on each of the seven after it.
    private func week(_ before: Double, _ now: Double) -> [(day: String, value: Double)] {
        let earlier = (2...8).map { (day: String(format: "2026-11-%02d", $0), value: before) }
        let later = (9...15).map { (day: String(format: "2026-11-%02d", $0), value: now) }
        return earlier + later
    }

    func testTheSpansSplitAtTheCutAndTheVerdictFollowsTheGoodDirection() throws {
        let summary = WhatChanged.summarize(series: ["hrv": week(50, 60), "rhr": week(50, 55)], span: 7, today: today)
        XCTAssertEqual(summary.rows.map(\.key), ["hrv", "rhr"])
        let hrv = summary.rows[0]
        XCTAssertEqual(hrv.beforeMean, 50)
        XCTAssertEqual(hrv.nowMean, 60)
        XCTAssertEqual(hrv.change, 0.2, accuracy: 1e-9)
        XCTAssertEqual(hrv.verdict, .better)
        XCTAssertEqual(hrv.split, 7)
        XCTAssertEqual(hrv.values.count, 14)
        // A higher resting pulse is the worse way.
        XCTAssertEqual(summary.rows[1].verdict, .worse)
    }

    /// The cut is the day key `span` days before today and belongs to the earlier half; the day key
    /// `2 * span` days back is where the earlier half starts, outside it.
    func testTheCutDayBelongsToTheEarlierHalfAndTheStartDayToNeither() throws {
        let series = week(50, 60) + [(day: "2026-11-01", value: 500)]
        let row = try XCTUnwrap(WhatChanged.row(WhatChanged.measures[1], series: series, span: 7, today: today))
        XCTAssertEqual(row.beforeMean, 50, "2026-11-01 lies before the earlier half")
        XCTAssertEqual(row.nowMean, 60, "2026-11-08 is not in the recent half")
        XCTAssertEqual(row.values.first, 50)
    }

    func testSmallMovesAreSteadyAndMovesWithoutAGoodDirectionAreNeutral() {
        XCTAssertEqual(WhatChanged.verdict(change: 0.019, higherIsBetter: true), .steady)
        XCTAssertEqual(WhatChanged.verdict(change: -0.019, higherIsBetter: nil), .steady)
        XCTAssertEqual(WhatChanged.verdict(change: 0.02, higherIsBetter: true), .better)
        XCTAssertEqual(WhatChanged.verdict(change: 0.3, higherIsBetter: nil), .neutral)
        XCTAssertEqual(WhatChanged.verdict(change: -0.3, higherIsBetter: false), .better)
    }

    /// A half with fewer readings than a third of the span is not compared, so a measure worn on two days
    /// cannot claim a move over a month.
    func testAThinHalfLeavesTheMeasureOut() {
        let thin = [(day: "2026-10-20", value: 50.0), (day: "2026-11-10", value: 60), (day: "2026-11-11", value: 60)]
        let summary = WhatChanged.summarize(series: ["hrv": thin], span: 30, today: today)
        XCTAssertTrue(summary.rows.isEmpty)
        XCTAssertEqual(summary.headline, .steady)
        XCTAssertNil(summary.lead)
    }

    func testRowsRankByTheSizeOfTheMoveAndTiesKeepTheTableOrder() {
        let summary = WhatChanged.summarize(series: [
            "steps": week(100, 90),       // -10 %
            "recovery": week(50, 55),     // +10 %
            "hrv": week(50, 75),          // +50 %
            "weight": week(100, 100.5),   // +0.5 %, steady
        ], span: 7, today: today)
        XCTAssertEqual(summary.rows.map(\.key), ["hrv", "recovery", "steps", "weight"])
        XCTAssertEqual(summary.better, 2)
        XCTAssertEqual(summary.worse, 1)
        XCTAssertEqual(summary.steady, 1)
    }

    /// More measures better: the strong word names the biggest of them.
    func testAStrongStretchNamesTheMeasureThatImprovedMost() {
        let summary = WhatChanged.summarize(series: [
            "rhr": week(50, 80),          // +60 %, worse, the largest move overall
            "hrv": week(50, 60),          // +20 %, better
            "recovery": week(50, 55),     // +10 %, better
        ], span: 7, today: today)
        XCTAssertEqual(summary.headline, .strong)
        XCTAssertEqual(summary.lead?.key, "hrv", "the lead moved the way most did, not the largest move")
    }

    func testAToughStretchNamesTheMeasureThatGotWorseMost() {
        let summary = WhatChanged.summarize(series: [
            "hrv": week(50, 40), "recovery": week(50, 45), "steps": week(100, 150),
        ], span: 7, today: today)
        XCTAssertEqual(summary.headline, .tougher)
        XCTAssertEqual(summary.lead?.key, "hrv")
    }

    /// A split stretch names the first that got better, even when a worse one moved further. The headline's
    /// detail and the meaning under it both read this one index, so they cannot name two measures.
    func testAMixedStretchNamesTheFirstThatGotBetter() {
        let summary = WhatChanged.summarize(series: [
            "rhr": week(50, 70),          // +40 %, worse
            "hrv": week(50, 55),          // +10 %, better
        ], span: 7, today: today)
        XCTAssertEqual(summary.rows.map(\.key), ["rhr", "hrv"])
        XCTAssertEqual(summary.headline, .mixed)
        XCTAssertEqual(summary.leadIndex, 1)
        XCTAssertEqual(summary.lead?.key, "hrv")
    }

    /// Only neutral and steady moves: nothing to name.
    func testNeutralMovesAloneReadAsSteady() {
        let summary = WhatChanged.summarize(series: ["strain": week(10, 20), "weight": week(100, 100)],
                                            span: 7, today: today)
        XCTAssertEqual(summary.rows.count, 2)
        XCTAssertEqual(summary.headline, .steady)
        XCTAssertNil(summary.leadIndex)
    }

    func testAMeasureThatStartedAtZeroHasNoShareToReport() {
        let summary = WhatChanged.summarize(series: ["steps": week(0, 100)], span: 7, today: today)
        XCTAssertTrue(summary.rows.isEmpty)
    }

    func testDayKeysStepBackAcrossMonthsAndYears() {
        XCTAssertEqual(WhatChanged.dayKey("2026-03-02", minus: 7), "2026-02-23")
        XCTAssertEqual(WhatChanged.dayKey("2026-11-05", minus: 14), "2026-10-22")
        XCTAssertEqual(WhatChanged.dayKey("2026-01-01", minus: 365), "2025-01-01")
        XCTAssertNil(WhatChanged.dayKey("not a day", minus: 1))
    }

    func testTheTableHoldsTheTenMeasuresOnce() {
        XCTAssertEqual(WhatChanged.measures.count, 10)
        XCTAssertEqual(Set(WhatChanged.measures.map(\.key)).count, 10)
        XCTAssertEqual(WhatChanged.readDays(forSpan: 7), 15)
    }
}
