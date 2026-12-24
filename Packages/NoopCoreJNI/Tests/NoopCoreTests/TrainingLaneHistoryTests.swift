import Foundation
import XCTest
import StrandAnalytics
import StrandCore
import WhoopStore
@testable import NoopCore

/// Review findings 4 and 5: every lane reader takes its store reads from one resolver (`TrainingLoadLanes.history`),
/// so the cardio low-volume guard reads the WHO minutes "enough?" counts, and the learning phase counts from the
/// lane's first history day in the store, whatever window the reader read.
final class TrainingLaneHistoryTests: XCTestCase {
    func testTheLanesReadTheStoredWHOMinutesAndTheStoresFirstDays() async throws {
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "strap", registeredWhoopIds: ["strap"])
        let computed = try XCTUnwrap(reader.rawComputedReadIds.first)
        let keys = ActiveMinutesDay.seriesKeys
        _ = try await store.upsertMetricSeries([
            MetricPoint(day: "2026-11-20", key: keys.sessionModerate, value: 30),
            MetricPoint(day: "2026-11-20", key: keys.everydayVigorous, value: 10),
            MetricPoint(day: "2026-11-21", key: keys.everydayModerate, value: 12),
        ], deviceId: computed)
        // The first workouts ever, long before any window a screen reads.
        let ride = WorkoutRow(startTs: 1_600_000_000, endTs: 1_600_003_600, sport: "Cycling", source: "manual",
                              durationS: 3_600, energyKcal: nil, avgHr: nil, maxHr: nil, strain: nil,
                              distanceM: nil, zonesJSON: nil, notes: nil, steps: nil)
        let lift = WorkoutRow(startTs: 1_590_000_000, endTs: 1_590_003_600, sport: "Strength Training",
                              source: "manual", durationS: 3_600, energyKcal: nil, avgHr: nil, maxHr: nil,
                              strain: nil, distanceM: nil, zonesJSON: nil, notes: nil, steps: nil)
        _ = try await store.upsertWorkouts([lift, ride], deviceId: "manual")

        let history = await TrainingLoadLanes.history(reader: reader, fromDay: "2026-11-01", toDay: "2026-11-30",
                                                      tzOffsetSeconds: 0)
        let stored = await reader.storedActiveMinutesByDay(fromDay: "2026-11-01", toDay: "2026-11-30")
        XCTAssertEqual(history.whoMinutesByDay, WHOGuideline.minutes(stored), "the one WHO figure")
        XCTAssertEqual(history.whoMinutesByDay?["2026-11-20"], 50)
        XCTAssertEqual(history.start.cardio, AnalyticsEngine.dayString(1_600_000_000, offsetSec: 0))
        XCTAssertEqual(history.start.strength, AnalyticsEngine.dayString(1_590_000_000, offsetSec: 0))

        let series = TrainingLoadLanes.cardioSeries(sessions: [], resolution: TrainingCardioLoadResolution(),
                                                    tzOffsetSeconds: 0, history: history)
        XCTAssertEqual(series.activity.whoMinutesByDay, history.whoMinutesByDay,
                       "the cardio guard reads the minutes enough? counts")
        XCTAssertEqual(series.activity.firstHistoryDay, history.start.cardio)
        let strength = TrainingLoadLanes.strengthActivity([], tzOffsetSeconds: 0, history: history)
        XCTAssertEqual(strength.firstHistoryDay, history.start.strength)
    }
}
