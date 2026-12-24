import XCTest
import GRDB
@testable import WhoopStore

/// `addToMetricSeries`: an additive cell (the day's hand-logged water) grows in ONE statement, so writers
/// that arrive together cannot read the same old total and each write it back plus their own amount.
final class MetricSeriesAddTests: XCTestCase {
    private let day = "2026-12-06"

    private func value(_ store: WhoopStore, key: String = "hydration", deviceId: String = "hydration") async throws -> Double? {
        try await store.metricSeries(deviceId: deviceId, key: key, from: day, to: day).first?.value
    }

    func testAddCreatesTheCellThenAccumulates() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.addToMetricSeries(250, day: day, key: "hydration", deviceId: "hydration")
        let first = try await value(store)
        XCTAssertEqual(first, 250)
        try await store.addToMetricSeries(500, day: day, key: "hydration", deviceId: "hydration")
        let second = try await value(store)
        XCTAssertEqual(second, 750)
    }

    func testAddLeavesOtherCellsAlone() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.upsertMetricSeries([MetricPoint(day: day, key: "hydrationImported", value: 900)],
                                           deviceId: "hydration")
        try await store.addToMetricSeries(250, day: day, key: "hydration", deviceId: "hydration")
        let imported = try await value(store, key: "hydrationImported")
        let otherDevice = try await value(store, deviceId: "devA")
        XCTAssertEqual(imported, 900, "the imported row is replaced by syncs, never added to")
        XCTAssertNil(otherDevice)
    }

    /// The lost drink: two watch entries arriving together both read 1000 and both wrote 1250. Every add
    /// must survive however the writers interleave.
    func testConcurrentAddsAllCount() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.upsertMetricSeries([MetricPoint(day: day, key: "hydration", value: 1000)],
                                           deviceId: "hydration")
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<20 {
                group.addTask {
                    try await store.addToMetricSeries(250, day: self.day, key: "hydration", deviceId: "hydration")
                }
            }
            try await group.waitForAll()
        }
        let total = try await value(store)
        XCTAssertEqual(total, 1000 + 20 * 250)
    }

    // MARK: - Once per write id (a watch entry resent after the phone stored it)

    private let t0 = Date(timeIntervalSince1970: 1_796_515_200)

    /// The phone stored a watch drink and was killed before it remembered the entry's id; the watch sends
    /// the entry again. The second delivery must find the id in the same transaction that added the water.
    func testTheSameWriteIdAddsOnce() async throws {
        let store = try await WhoopStore.inMemory()
        let id = UUID().uuidString
        let first = try await store.addToMetricSeries(250, day: day, key: "hydration", deviceId: "hydration",
                                                      onceFor: id, now: t0)
        let again = try await store.addToMetricSeries(250, day: day, key: "hydration", deviceId: "hydration",
                                                      onceFor: id, now: t0.addingTimeInterval(60))
        XCTAssertTrue(first)
        XCTAssertFalse(again, "already applied: nothing added")
        let total = try await value(store)
        XCTAssertEqual(total, 250)
    }

    func testDifferentWriteIdsBothAdd() async throws {
        let store = try await WhoopStore.inMemory()
        for _ in 0..<2 {
            let added = try await store.addToMetricSeries(250, day: day, key: "hydration", deviceId: "hydration",
                                                          onceFor: UUID().uuidString, now: t0)
            XCTAssertTrue(added)
        }
        let total = try await value(store)
        XCTAssertEqual(total, 500)
    }

    /// Two deliveries of one entry racing each other still add once.
    func testConcurrentDeliveriesOfOneWriteIdAddOnce() async throws {
        let store = try await WhoopStore.inMemory()
        let id = UUID().uuidString
        let added = try await withThrowingTaskGroup(of: Bool.self) { group -> Int in
            for _ in 0..<8 {
                group.addTask {
                    try await store.addToMetricSeries(250, day: self.day, key: "hydration", deviceId: "hydration",
                                                      onceFor: id, now: self.t0)
                }
            }
            var n = 0
            for try await ok in group where ok { n += 1 }
            return n
        }
        XCTAssertEqual(added, 1)
        let total = try await value(store)
        XCTAssertEqual(total, 250)
    }

    /// The applied ids are kept as long as the watch link remembers its own (30 days) and then dropped, so
    /// the record cannot grow without bound.
    func testAppliedIdsAreForgottenAfterTheRetention() async throws {
        let store = try await WhoopStore.inMemory()
        let old = UUID().uuidString
        try await store.addToMetricSeries(250, day: day, key: "hydration", deviceId: "hydration",
                                          onceFor: old, now: t0)
        let later = t0.addingTimeInterval(WhoopStore.appliedAddRetention + 3600)
        try await store.addToMetricSeries(100, day: day, key: "hydration", deviceId: "hydration",
                                          onceFor: UUID().uuidString, now: later)
        let kept = try await store.appliedAddIdCount()
        XCTAssertEqual(kept, 1, "the 30-day-old id was pruned by the newer add")
    }
}

private extension WhoopStore {
    func appliedAddIdCount() throws -> Int {
        try syncRead { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM cursors WHERE name LIKE 'applied-add:%'") ?? 0
        }
    }
}
