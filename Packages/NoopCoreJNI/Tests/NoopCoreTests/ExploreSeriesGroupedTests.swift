import XCTest
import StrandCore
import StrandAnalytics
import WhoopStore

/// Reading many series at once must answer exactly what reading them one by one answers: the same days, the
/// same values, the same precedence (daily column, then computed, then imported; the active strap wins within
/// each layer), the same suppressed sleep days. AgeLess reads 34 series per screen this way. The read lives in
/// StrandCore; its test sits here beside the AgeLess tests that use it, so one package build runs both.
final class ExploreSeriesGroupedTests: XCTestCase {
    private static let active = "strap-a"
    private static let canonical = MetricResolver.whoopSource

    private func reader(_ store: WhoopStore) -> StoreReader {
        StoreReader(store: store, activeDeviceId: Self.active, registeredWhoopIds: [Self.active])
    }

    private static var agelessKeys: [String] {
        let c = HealthspanEngine.Component.allCases
        return [DailyAnalysis.healthspanAgeKey, DailyAnalysis.healthspanPaceKey, DailyAnalysis.healthspanCoveredDaysKey,
                DailyAnalysis.healthspanVO2SourceKey, DailyAnalysis.healthspanVO2DayKey,
                DailyAnalysis.healthspanBodyFatDayKey, DailyAnalysis.healthspanVO2FloorKey]
            + c.map(DailyAnalysis.healthspanInputKey) + c.map(DailyAnalysis.healthspanRecentInputKey)
            + c.map(DailyAnalysis.healthspanCountKey)
    }

    /// Four ids carry overlapping days, so a wrong layer order or a wrong winner inside a layer shows.
    private func fixture() async throws -> WhoopStore {
        let store = try await WhoopStore.inMemory()
        let keys = Self.agelessKeys + ["recovery", "sleep_total_min", "skin_temp", "sleep_performance", "hrv"]
        let ids = [Self.active + "-noop", Self.canonical + "-noop", Self.active, Self.canonical]
        for (i, id) in ids.enumerated() {
            var rows: [MetricPoint] = []
            for (k, key) in keys.enumerated() {
                for d in stride(from: i, to: 40, by: 2 + i) {
                    let day = String(format: "2026-10-%02d", 1 + d % 28)
                    let value = key == "skin_temp" ? (d % 3 == 0 ? 33.5 : 0.4) : Double(i * 1000 + k * 10 + d)
                    rows.append(MetricPoint(day: day, key: key, value: value))
                }
            }
            _ = try await store.upsertMetricSeries(rows, deviceId: id)
        }
        // A key nobody asks for, under the same ids: the grouped read must not let it leak in.
        _ = try await store.upsertMetricSeries([MetricPoint(day: "2026-10-03", key: "hs_unrelated", value: 1)],
                                               deviceId: Self.active + "-noop")
        // Another source's own series.
        _ = try await store.upsertMetricSeries([MetricPoint(day: "2026-10-04", key: "steps", value: 9_000)],
                                               deviceId: MetricResolver.appleHealthSource)
        return store
    }

    private func dailyRows() -> [DailyMetric] {
        (1...12).map { d in
            DailyMetric(day: String(format: "2026-10-%02d", d), totalSleepMin: 400 + Double(d), efficiency: 0.9,
                        deepMin: 60, remMin: 90, lightMin: 200, disturbances: 3, restingHr: 55, avgHrv: 60,
                        recovery: Double(50 + d), strain: 10, exerciseCount: 0)
        }
    }

    private func assertSame(_ grouped: [String: [(day: String, value: Double)]], _ single: (String) async -> [(day: String, value: Double)],
                            keys: [String], file: StaticString = #filePath, line: UInt = #line) async {
        XCTAssertEqual(Set(grouped.keys), Set(keys), "one entry per key asked for", file: file, line: line)
        for key in keys {
            let one = await single(key)
            let many = grouped[key] ?? []
            XCTAssertEqual(many.map(\.day), one.map(\.day), key, file: file, line: line)
            XCTAssertEqual(many.map(\.value), one.map(\.value), key, file: file, line: line)
        }
    }

    func testAgelessKeysMatchThePerKeyReads() async throws {
        let read = reader(try await fixture())
        let keys = Self.agelessKeys
        XCTAssertEqual(keys.count, 34)
        let grouped = await read.exploreSeries(keys: keys, source: "my-whoop", from: "0000-01-01", to: "2026-10-20",
                                               dailyRows: [], suppressedSleepWakeDays: [])
        await assertSame(grouped, { key in
            await read.exploreSeries(key: key, source: "my-whoop", from: "0000-01-01", to: "2026-10-20",
                                     dailyRows: [], suppressedSleepWakeDays: [])
        }, keys: keys)
        XCTAssertFalse((grouped[DailyAnalysis.healthspanAgeKey] ?? []).isEmpty, "the fixture is not empty")
    }

    func testDailyColumnsSuppressionSkinTempAndOtherSourcesMatchToo() async throws {
        let read = reader(try await fixture())
        let rows = dailyRows()
        let suppressed: Set<String> = ["2026-10-05", "2026-10-07"]
        let keys = ["recovery", "sleep_total_min", "skin_temp", "sleep_performance", "hrv", "steps",
                    NutritionReads.caloriesKey, "no_such_key"]
        for source in ["my-whoop", MetricResolver.appleHealthSource] {
            let grouped = await read.exploreSeries(keys: keys, source: source, from: "2026-10-02", to: "2026-10-25",
                                                   dailyRows: rows, suppressedSleepWakeDays: suppressed)
            await assertSame(grouped, { key in
                await read.exploreSeries(key: key, source: source, from: "2026-10-02", to: "2026-10-25",
                                         dailyRows: rows, suppressedSleepWakeDays: suppressed)
            }, keys: keys)
        }
    }

    func testTheStoreReadsSeveralKeysAndIdsInOneQuery() async throws {
        let store = try await fixture()
        let ids = [Self.active + "-noop", Self.canonical]
        let keys = [DailyAnalysis.healthspanAgeKey, "recovery"]
        let grouped = try await store.metricSeries(deviceIds: ids, keys: keys, from: "2026-10-01", to: "2026-10-31")
        XCTAssertEqual(Set(grouped.keys), Set(ids))
        for id in ids {
            var expected: [MetricPoint] = []
            for key in keys {
                expected += try await store.metricSeries(deviceId: id, key: key, from: "2026-10-01", to: "2026-10-31")
            }
            let got = grouped[id] ?? []
            XCTAssertEqual(Set(got.map { "\($0.key)|\($0.day)|\($0.value)" }),
                           Set(expected.map { "\($0.key)|\($0.day)|\($0.value)" }), id)
            XCTAssertEqual(got.map(\.day), got.map(\.day).sorted(), "oldest day first")
        }
        let none = try await store.metricSeries(deviceIds: [], keys: keys, from: "2026-10-01", to: "2026-10-31")
        XCTAssertTrue(none.isEmpty)
    }
}
