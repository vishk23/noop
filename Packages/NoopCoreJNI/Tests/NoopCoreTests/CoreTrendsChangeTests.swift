import XCTest
import NoopCore
import StrandAnalytics
import StrandCore
import WhoopStore

/// Trends' "What changed" as Android reads it (`trends.changeSummary`): the store read the iPhone makes, the
/// shared comparison, and the measure the summary names.
final class CoreTrendsChangeTests: XCTestCase {

    /// Fourteen scored days: Charge and heart rate variability up, resting pulse up (worse), sleep unchanged.
    private func reader() async throws -> StoreReader {
        let store = try await WhoopStore.inMemory()
        let rows = (2...15).map { d -> DailyMetric in
            let recent = d > 8
            return DailyMetric(day: String(format: "2026-11-%02d", d), totalSleepMin: 420, efficiency: 0.9,
                               deepMin: 80, remMin: 90, lightMin: 250, disturbances: 3,
                               restingHr: recent ? 60 : 50, avgHrv: recent ? 75 : 50,
                               recovery: recent ? 66 : 60, strain: 40, exerciseCount: 0)
        }
        _ = try await store.upsertDailyMetrics(rows, deviceId: "my-whoop-noop")
        return StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: [])
    }

    func testTheSummaryRanksTheStoredMeasuresAndNamesTheLead() async throws {
        let summary = await CoreTrendsChange.summary(reader: try await reader(), span: 7, today: "2026-11-15")
        let byKey = Dictionary(uniqueKeysWithValues: summary.rows.map { ($0.key, $0) })
        XCTAssertEqual(byKey["hrv"]?.verdict, "better")
        XCTAssertEqual(byKey["hrv"]?.beforeMean, 50)
        XCTAssertEqual(byKey["hrv"]?.nowMean, 75)
        XCTAssertEqual(byKey["hrv"]?.split, 7)
        XCTAssertEqual(byKey["rhr"]?.verdict, "worse")
        XCTAssertEqual(byKey["recovery"]?.verdict, "better")
        XCTAssertEqual(byKey["sleep_total_min"]?.verdict, "steady")
        XCTAssertEqual(byKey["strain"]?.verdict, "steady")
        // Largest move first: HRV +50 %, resting pulse +20 %, Charge +10 %.
        XCTAssertEqual(Array(summary.rows.prefix(3).map(\.key)), ["hrv", "rhr", "recovery"])
        XCTAssertEqual(summary.headline, "strong")
        XCTAssertEqual(summary.lead, "hrv")
        XCTAssertEqual(summary.better, 2)
        XCTAssertEqual(summary.worse, 1)
        XCTAssertEqual(summary.better + summary.worse + summary.steady, summary.rows.count)
        // The "Other measures" words: the catalog's name, the means with its precision and unit, the readings.
        XCTAssertFalse(byKey["hrv"]?.title.isEmpty ?? true)
        XCTAssertEqual(byKey["hrv"]?.before, "50 ms")
        XCTAssertEqual(byKey["hrv"]?.now, "75 ms")
        XCTAssertFalse(byKey["hrv"]?.readingsLine.isEmpty ?? true)
        if let sleep = byKey["sleep_total_min"] { XCTAssertTrue(sleep.now.hasSuffix(" h"), sleep.now) }
    }

    /// The core's answer equals `WhatChanged` over the same series, so Android's card and the iPhone's agree.
    func testTheSummaryIsTheSharedComparisonOfTheExploreSeries() async throws {
        let r = try await reader()
        let rows = await CoreRead.dailyRows(from: "2026-10-01", to: "2026-11-16", reader: r)
        var series: [String: [(day: String, value: Double)]] = [:]
        for m in WhatChanged.measures {
            series[m.key] = await r.exploreSeries(key: m.key, source: m.source, from: "2026-10-01", to: "2026-11-16",
                                                  dailyRows: rows, suppressedSleepWakeDays: [])
        }
        let shared = WhatChanged.summarize(series: series, span: 7, today: "2026-11-15")
        let core = await CoreTrendsChange.summary(reader: r, span: 7, today: "2026-11-15")
        XCTAssertEqual(core.rows.map(\.key), shared.rows.map(\.key))
        XCTAssertEqual(core.rows.map(\.change), shared.rows.map(\.change))
        XCTAssertEqual(core.lead, shared.lead?.key)
        XCTAssertEqual(core.headline, shared.headline.rawValue)
    }

    func testAnEmptyStoreReadsAsSteadyWithNoRows() async throws {
        let store = try await WhoopStore.inMemory()
        let r = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: [])
        let summary = await CoreTrendsChange.summary(reader: r, span: 30, today: "2026-11-15")
        XCTAssertTrue(summary.rows.isEmpty)
        XCTAssertNil(summary.lead)
        XCTAssertEqual(summary.headline, "steady")
        XCTAssertEqual(CoreRead.json(summary),
                       #"{"better":0,"headline":"steady","rows":[],"span":30,"steady":0,"worse":0}"#)
    }
}
