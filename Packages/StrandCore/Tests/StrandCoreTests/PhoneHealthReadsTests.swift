import XCTest
@testable import StrandCore
import WhoopStore

/// Phone health data is read from both namespaces a phone files it under: Apple Health on iOS, Health Connect on
/// Android. An Android install keeps it under `health-connect` alone, and every read here must find it there.
final class PhoneHealthReadsTests: XCTestCase {
    private let apple = MetricResolver.appleHealthSource
    private let healthConnect = MetricResolver.healthConnectSource

    private func day(_ day: String, steps: Int? = nil, activeKcal: Double? = nil, vo2max: Double? = nil,
                     weightKg: Double? = nil) -> AppleDaily {
        AppleDaily(day: day, steps: steps, activeKcal: activeKcal, basalKcal: nil, vo2max: vo2max,
                   avgHr: nil, maxHr: nil, walkingHr: nil, weightKg: weightKg)
    }

    // MARK: - Daily rows

    func testHealthConnectOnlyDailyRowsAreRead() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await store.upsertAppleDaily([day("2026-11-02", steps: 8_000, activeKcal: 410)], deviceId: healthConnect)

        let rows = try await PhoneHealthReads.daily(store: store, from: "2026-11-01", to: "2026-11-03")

        XCTAssertEqual(rows.map(\.day), ["2026-11-02"])
        XCTAssertEqual(rows.first?.steps, 8_000)
        XCTAssertEqual(rows.first?.activeKcal, 410)
    }

    func testAppleOnlyDailyRowsPassThroughUnchanged() async throws {
        let store = try await WhoopStore.inMemory()
        let rows = [day("2026-11-01", steps: 5_000, weightKg: 70), day("2026-11-02", steps: 7_000)]
        _ = try await store.upsertAppleDaily(rows, deviceId: apple)

        let read = try await PhoneHealthReads.daily(store: store, from: "2026-11-01", to: "2026-11-02")

        XCTAssertEqual(read, rows)
    }

    func testADayInBothNamespacesTakesTheLargerCountsAndAppleForTheRest() {
        let merged = PhoneHealthReads.merged([
            [day("2026-11-02", steps: 6_000, activeKcal: 500, weightKg: 71)],
            [day("2026-11-02", steps: 9_000, activeKcal: 300, vo2max: 44, weightKg: 69)],
        ])

        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].steps, 9_000)        // the same walk twice is the larger count, never the sum
        XCTAssertEqual(merged[0].activeKcal, 500)
        XCTAssertEqual(merged[0].weightKg, 71)        // a reading: the first namespace that has one
        XCTAssertEqual(merged[0].vo2max, 44)          // ...and the other's where the first has none
    }

    func testMergedDailyRowsAreOrderedByDay() {
        let merged = PhoneHealthReads.merged([[day("2026-11-03", steps: 1)], [day("2026-11-01", steps: 2)]])
        XCTAssertEqual(merged.map(\.day), ["2026-11-01", "2026-11-03"])
    }

    // MARK: - Step hours

    func testStepHoursTakeTheLargerCountOfAnHour() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await store.upsertAppleStepHours([(ts: 3_600, steps: 400), (ts: 7_200, steps: 100)], deviceId: apple)
        _ = try await store.upsertAppleStepHours([(ts: 3_600, steps: 900), (ts: 10_800, steps: 50)], deviceId: healthConnect)

        let hours = try await PhoneHealthReads.stepHours(store: store, fromTs: 0, toTs: 20_000)

        XCTAssertEqual(hours.map(\.ts), [3_600, 7_200, 10_800])
        XCTAssertEqual(hours.map(\.steps), [900, 100, 50])
    }

    // MARK: - VO2max

    func testVO2maxPrefersAppleOnADayAndFillsOtherDaysFromHealthConnect() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await store.upsertMetricSeries([MetricPoint(day: "2026-11-01", key: "vo2max", value: 46)], deviceId: apple)
        _ = try await store.upsertMetricSeries([MetricPoint(day: "2026-11-01", key: "vo2max", value: 40),
                                                MetricPoint(day: "2026-11-05", key: "vo2max", value: 41)],
                                               deviceId: healthConnect)

        let readings = try await PhoneHealthReads.vo2max(store: store, from: "2026-10-01", to: "2026-11-30")

        XCTAssertEqual(readings.map(\.day), ["2026-11-01", "2026-11-05"])
        XCTAssertEqual(readings.map(\.value), [46, 41])
        XCTAssertEqual(readings.map(\.source), [apple, healthConnect])
    }

    // MARK: - Detected-bout dedup

    func testDetectedBoutsAreCheckedAgainstBothPhoneNamespaces() {
        XCTAssertEqual(DailyAnalysis.detectorRealWorkoutNamespaces(deviceId: "my-whoop"),
                       ["my-whoop", apple, healthConnect])
    }

    func testACollidingRowIsWrittenBackUnderItsOwnNamespace() {
        XCTAssertEqual(DailyAnalysis.detectorRealWorkoutOwner(source: "health-connect", deviceId: "my-whoop"), healthConnect)
        XCTAssertEqual(DailyAnalysis.detectorRealWorkoutOwner(source: "apple-health", deviceId: "my-whoop"), apple)
        XCTAssertEqual(DailyAnalysis.detectorRealWorkoutOwner(source: "apple_health", deviceId: "my-whoop"), apple)
        XCTAssertEqual(DailyAnalysis.detectorRealWorkoutOwner(source: "manual", deviceId: "my-whoop"), "my-whoop")
        XCTAssertEqual(DailyAnalysis.detectorRealWorkoutOwner(source: "whoop", deviceId: "my-whoop"), "my-whoop")
    }
}
