import XCTest
@testable import StrandCore
import WhoopStore

final class MaxHeartRateHistoryTests: XCTestCase {
    /// Inside the window every day resolves to the applied value; before it, days keep what they were scored with.
    func testTheCurrentValueHoldsOverTheWindowAndNotBeforeIt() {
        let journal = [(day: "2026-10-01", value: 190), (day: "2026-11-20", value: 175), (day: "2026-11-29", value: 182)]
        let rewritten = MaxHeartRateHistory.rewritten(journal: journal, fromDay: "2026-11-10", value: 182)
        XCTAssertEqual(rewritten.map(\.day), ["2026-10-01", "2026-11-10"])
        let byDay = DailyAnalysis.hrmaxByDay(days: ["2026-11-09", "2026-11-10", "2026-11-21", "2026-11-30"],
                                             journal: rewritten, fallback: 182)
        XCTAssertEqual(byDay["2026-11-09"], 190)
        XCTAssertEqual(byDay["2026-11-10"], 182)
        XCTAssertEqual(byDay["2026-11-21"], 182)
        XCTAssertEqual(byDay["2026-11-30"], 182)
    }

    /// The window is the pass's own 21 days, today included.
    func testTheWindowStartsTwentyDaysBeforeToday() {
        let noonUTC = Date(timeIntervalSince1970: 1_796_126_400) // 2026-12-01 12:00 UTC
        XCTAssertEqual(MaxHeartRateHistory.firstDay(now: noonUTC, offsetSec: 0), "2026-11-11")
        XCTAssertEqual(MaxHeartRateHistory.firstDay(now: noonUTC, offsetSec: 0, days: 1), "2026-12-01")
    }

    /// The store ends up holding exactly the rewritten journal.
    func testApplyRewritesTheStoredJournal() async throws {
        let store = try await WhoopStore.inMemory()
        let key = DailyAnalysis.hrmaxEffectiveKey
        _ = try await store.upsertMetricSeries([MetricPoint(day: "2026-10-01", key: key, value: 190),
                                                MetricPoint(day: "2026-11-20", key: key, value: 175)],
                                               deviceId: "my-whoop-noop")
        let ok = await MaxHeartRateHistory.apply(store: store, deviceId: "my-whoop", value: 182, fromDay: "2026-11-11")
        XCTAssertTrue(ok)
        let stored = try await store.metricSeries(deviceId: "my-whoop-noop", key: key, from: "0000-01-01", to: "9999-12-31")
        XCTAssertEqual(stored.map(\.day), ["2026-10-01", "2026-11-11"])
        XCTAssertEqual(stored.map(\.value), [190, 182])
    }
}
