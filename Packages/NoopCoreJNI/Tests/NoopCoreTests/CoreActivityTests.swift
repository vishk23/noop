import Foundation
import XCTest
@testable import NoopCore
import StrandCore
import WhoopProtocol
import WhoopStore

final class CoreActivityTests: XCTestCase {
    func testSuggestionsUseCanonicalRestingHeartRateAfterRePairing() async throws {
        let store = try await WhoopStore.inMemory()
        let device = "whoop-repaired"
        let calendar = Calendar.current
        let midnight = Int(calendar.startOfDay(for: Date()).timeIntervalSince1970)
        let start = midnight + 12 * 3_600
        let end = start + 30 * 60
        let now = end + 20 * 60
        let day = ActivitySuggestions.dayKey(start, calendar)
        let daily = DailyMetric(day: day, totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil,
                                lightMin: nil, disturbances: nil, restingHr: 55, avgHrv: nil, recovery: nil,
                                strain: nil, exerciseCount: nil, spo2Pct: nil, skinTempDevC: nil,
                                respRateBpm: nil, steps: nil, activeKcalEst: nil)
        _ = try await store.upsertDailyMetrics([daily], deviceId: MetricResolver.whoopSource + "-noop")
        let samples = (start ..< now).map { HRSample(ts: $0, bpm: $0 < end ? 165 : 65) }
        try await store.insert(Streams(hr: samples), deviceId: device)
        let reader = StoreReader(store: store, activeDeviceId: device, registeredWhoopIds: [device])

        let result = await CoreActivity.list(reader: reader, args: ["maxHR": 185], now: now)

        XCTAssertEqual(result.toAsk.map(\.track), ["heartRate"])
        XCTAssertEqual(result.toAsk.first?.start, start)
        XCTAssertEqual(result.toAsk.first?.end, end)
    }
}
