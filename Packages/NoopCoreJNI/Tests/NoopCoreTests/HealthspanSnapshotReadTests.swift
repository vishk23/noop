import XCTest
import StrandAnalytics
import StrandCore
import WhoopStore
@testable import NoopCore

/// The AgeLess reads must show the same numbers however they read the store: the newest week alone equals the
/// last week of the full snapshot, and the full snapshot read in one grouped query equals the one read key by
/// key. The fixture is synthetic (weekly rows written straight into an in-memory store), not a wearer's data.
@MainActor
final class HealthspanSnapshotReadTests: XCTestCase {
    /// Counts the reads and, with `grouped` off, answers a grouped read key by key (the protocol's default),
    /// which is how every AgeLess read worked before the grouped one.
    final class CountingReader: HealthspanSeriesReading {
        let base: CoreAgeLess.Reader
        let grouped: Bool
        var singleReads = 0
        var groupedReads = 0
        init(_ base: CoreAgeLess.Reader, grouped: Bool) {
            self.base = base
            self.grouped = grouped
        }
        func healthspanSeries(key: String, days: Int?) async -> [(day: String, value: Double)] {
            singleReads += 1
            return await base.healthspanSeries(key: key, days: days)
        }
        func healthspanSeries(keys: [String], days: Int?) async -> [String: [(day: String, value: Double)]] {
            guard grouped else {
                var out: [String: [(day: String, value: Double)]] = [:]
                for key in keys { out[key] = await healthspanSeries(key: key, days: days) }
                return out
            }
            groupedReads += 1
            return await base.healthspanSeries(keys: keys, days: days)
        }
    }

    private let now = Date()

    private func day(_ daysAgo: Int) -> String {
        StoreReader.localDayKey(now.addingTimeInterval(-Double(daysAgo) * 86_400))
    }

    /// `weeks` weekly rows, newest two days ago. `unpricedNewest` stores the newest week's age but no inputs,
    /// so it names a week no screen can price. Noise rows under other keys stand for the rest of the store.
    private func fixture(weeks: Int, unpricedNewest: Bool = false, noiseDays: Int = 0) async throws -> CoreAgeLess.Reader {
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: [])
        var rows: [MetricPoint] = []
        for w in 0..<weeks {
            let d = day(2 + 7 * w)
            let k = Double(w % 9)
            rows.append(MetricPoint(day: d, key: DailyAnalysis.healthspanAgeKey, value: 38 + k / 10))
            if w == 0 && unpricedNewest { continue }
            rows += [
                MetricPoint(day: d, key: DailyAnalysis.healthspanInputKey(.sleepDuration), value: 6.2 + k / 10),
                MetricPoint(day: d, key: DailyAnalysis.healthspanInputKey(.dailySteps), value: 5_000 + 300 * k),
                MetricPoint(day: d, key: DailyAnalysis.healthspanInputKey(.restingHR), value: 64 - k),
                MetricPoint(day: d, key: DailyAnalysis.healthspanInputKey(.vo2max), value: 38 + k),
                MetricPoint(day: d, key: DailyAnalysis.healthspanRecentInputKey(.sleepDuration), value: 6.4 + k / 10),
                MetricPoint(day: d, key: DailyAnalysis.healthspanRecentInputKey(.dailySteps), value: 5_500 + 200 * k),
                MetricPoint(day: d, key: DailyAnalysis.healthspanCountKey(.sleepDuration), value: 40 - k),
                MetricPoint(day: d, key: DailyAnalysis.healthspanCountKey(.vo2max), value: 2),
                MetricPoint(day: d, key: DailyAnalysis.healthspanPaceKey, value: 0.9 + k / 50),
                MetricPoint(day: d, key: DailyAnalysis.healthspanCoveredDaysKey, value: w < 3 ? 30 + k : 91),
                MetricPoint(day: d, key: DailyAnalysis.healthspanVO2SourceKey, value: 1),
                MetricPoint(day: d, key: DailyAnalysis.healthspanVO2DayKey, value: 20_400 + Double(w)),
                MetricPoint(day: d, key: DailyAnalysis.healthspanVO2FloorKey, value: 31),
            ]
            if w % 4 == 0 {
                rows.append(MetricPoint(day: d, key: DailyAnalysis.healthspanBodyFatDayKey, value: 20_300 + Double(w)))
            }
        }
        for n in 0..<noiseDays {
            for key in ["recovery", "hrv", "strain", "steps", "sleep_performance", "energy_kcal"] {
                rows.append(MetricPoint(day: day(n), key: key, value: Double(n)))
            }
        }
        _ = try await store.upsertMetricSeries(rows, deviceId: "my-whoop-noop")
        return CoreAgeLess.Reader(reader: reader, now: now)
    }

    private func assertSameWeek(_ a: HealthspanWeek?, _ b: HealthspanWeek?, file: StaticString = #filePath, line: UInt = #line) {
        guard let a, let b else {
            XCTAssertTrue(a == nil && b == nil, "one side has a week, the other none", file: file, line: line)
            return
        }
        XCTAssertEqual(a.day, b.day, file: file, line: line)
        XCTAssertEqual(a.inputs, b.inputs, file: file, line: line)
        XCTAssertEqual(a.recentInputs, b.recentInputs, file: file, line: line)
        XCTAssertEqual(a.result, b.result, file: file, line: line)
        XCTAssertEqual(a.pace, b.pace, file: file, line: line)
        XCTAssertEqual(a.coveredDays, b.coveredDays, file: file, line: line)
        XCTAssertEqual(a.vo2Source, b.vo2Source, file: file, line: line)
        XCTAssertEqual(a.counts, b.counts, file: file, line: line)
        XCTAssertEqual(a.vo2Day, b.vo2Day, file: file, line: line)
        XCTAssertEqual(a.bodyFatDay, b.bodyFatDay, file: file, line: line)
        XCTAssertEqual(a.vo2Floor, b.vo2Floor, file: file, line: line)
    }

    func testGroupedReadBuildsTheSameWeeksAsThePerKeyRead() async throws {
        let base = try await fixture(weeks: 20)
        let perKey = CountingReader(base, grouped: false)
        let grouped = CountingReader(base, grouped: true)
        let loadedA = await HealthspanSnapshot.load(repo: perKey, age: 40, sex: .male)
        let loadedB = await HealthspanSnapshot.load(repo: grouped, age: 40, sex: .male)
        let a = try XCTUnwrap(loadedA), b = try XCTUnwrap(loadedB)
        XCTAssertEqual(a.weeks.count, 20)
        XCTAssertEqual(a.weeks.map(\.day), b.weeks.map(\.day))
        for (x, y) in zip(a.weeks, b.weeks) { assertSameWeek(x, y) }
        XCTAssertEqual(perKey.singleReads, 34, "the per-key read is the 34 queries the report counted")
        XCTAssertEqual(grouped.groupedReads, 1)
        XCTAssertEqual(grouped.singleReads, 0, "the full snapshot is one grouped read")
    }

    func testLatestWeekIsTheFullSnapshotsLastWeek() async throws {
        let base = try await fixture(weeks: 20)
        let full = await HealthspanSnapshot.load(repo: base, age: 40, sex: .female)
        let reader = CountingReader(base, grouped: true)
        let latest = await HealthspanSnapshot.latestWeek(repo: reader, age: 40, sex: .female)
        XCTAssertEqual(latest?.day, day(2))
        assertSameWeek(latest, full?.weeks.last)
        XCTAssertEqual(reader.singleReads + reader.groupedReads, 2, "the newest day, then that week's values")
    }

    func testLatestWeekFallsBackWhenTheNewestStoredWeekDoesNotPrice() async throws {
        let base = try await fixture(weeks: 6, unpricedNewest: true)
        let full = await HealthspanSnapshot.load(repo: base, age: 40, sex: .male)
        let latest = await HealthspanSnapshot.latestWeek(repo: base, age: 40, sex: .male)
        XCTAssertEqual(latest?.day, day(9), "the newest week that prices")
        assertSameWeek(latest, full?.weeks.last)
    }

    func testLatestInputsAreTheLatestWeeksInputs() async throws {
        let base = try await fixture(weeks: 6)
        let inputs = await HealthspanSnapshot.latestInputs(repo: base, age: 40, sex: .male)
        let full = await HealthspanSnapshot.load(repo: base, age: 40, sex: .male)
        XCTAssertEqual(inputs, full?.weeks.last?.inputs)
    }

    func testNothingStoredGivesNoWeekEitherWay() async throws {
        let base = try await fixture(weeks: 0)
        let full = await HealthspanSnapshot.load(repo: base, age: 40, sex: .male)
        let latest = await HealthspanSnapshot.latestWeek(repo: base, age: 40, sex: .male)
        XCTAssertNil(full)
        XCTAssertNil(latest)
    }

    /// Android's Today tile reads the newest week through `ageless.latest`: the same week, encoded the same way,
    /// as the last week of `ageless.snapshot`, and the same gap.
    func testCoreLatestIsTheSnapshotsLastWeek() async throws {
        for unpriced in [false, true] {
            let base = try await fixture(weeks: 8, unpricedNewest: unpriced)
            let full = await CoreAgeLess.snapshot(reader: base.reader, age: 40, sex: "female", now: now)
            let latest = await CoreAgeLess.latest(reader: base.reader, age: 40, sex: "female", now: now)
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            XCTAssertEqual(latest.weeks.count, 1)
            XCTAssertEqual(try encoder.encode(latest.weeks), try encoder.encode(Array(full.weeks.suffix(1))))
            XCTAssertEqual(latest.today, full.today)
            XCTAssertEqual(latest.gapNights, full.gapNights)
        }
        let empty = try await fixture(weeks: 0)
        let none = await CoreAgeLess.latest(reader: empty.reader, age: 40, sex: "male", now: now)
        XCTAssertTrue(none.weeks.isEmpty)
        let three = try await fixture(weeks: 3)
        let noAge = await CoreAgeLess.latest(reader: three.reader, age: 0, sex: "male", now: now)
        XCTAssertTrue(noAge.weeks.isEmpty)
    }

    /// Timing on a synthetic fixture: about four years of weekly AgeLess rows plus six other series a day.
    /// Printed for the record; the assertion is only that the newest-week path is not slower than the full one.
    func testTimingOnASyntheticFixture() async throws {
        let base = try await fixture(weeks: 210, noiseDays: 1_460)
        func time(_ label: String, runs: Int = 5, _ body: () async -> Void) async -> Double {
            var best = Double.infinity
            for _ in 0..<runs {
                let start = Date()
                await body()
                best = min(best, Date().timeIntervalSince(start))
            }
            print(String(format: "[ageless-timing] %@: best of %d = %.1f ms", label, runs, best * 1000))
            return best
        }
        let perKey = await time("full, per key (34 reads)") {
            _ = await HealthspanSnapshot.load(repo: CountingReader(base, grouped: false), age: 40, sex: .male)
        }
        let grouped = await time("full, grouped (1 read)") {
            _ = await HealthspanSnapshot.load(repo: base, age: 40, sex: .male)
        }
        let latest = await time("newest week only") {
            _ = await HealthspanSnapshot.latestWeek(repo: base, age: 40, sex: .male)
        }
        XCTAssertLessThanOrEqual(latest, max(perKey, grouped))
    }
}
