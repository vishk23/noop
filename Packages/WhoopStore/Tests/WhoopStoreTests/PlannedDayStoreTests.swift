import XCTest
import GRDB
import StrandTraining
@testable import WhoopStore

final class PlannedDayStoreTests: XCTestCase {
    private func entry(_ id: String, day: String, source: PlannedDay.Source = .coach,
                       status: PlannedDay.Status = .planned, title: String = "Walk") -> PlannedDay {
        PlannedDay(id: id, day: day, source: source, intent: .easy, family: .walking, title: title,
                   routineId: nil, durationMin: 30, zone: 2, status: status, detail: "{\"k\":1}",
                   createdAt: 100, updatedAt: 100)
    }

    /// v96 adds one table on a store that already holds data and leaves every existing row alone.
    func testV96AddsThePlannedDayTableWithoutTouchingOtherRows() throws {
        let dbQueue = try DatabaseQueue()
        try WhoopStore.makeMigrator().migrate(dbQueue, upTo: "v95-food-classification")
        try dbQueue.write { db in
            try db.execute(sql: "INSERT INTO hrSample (deviceId, ts, bpm) VALUES ('my-whoop', 1, 60)")
            XCTAssertFalse(try db.tableExists("plannedDay"))
        }
        try WhoopStore.makeMigrator().migrate(dbQueue)
        try dbQueue.read { db in
            XCTAssertTrue(try db.tableExists("plannedDay"))
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM plannedDay"), 0)
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT bpm FROM hrSample WHERE ts = 1"), 60)
            XCTAssertTrue(try db.indexes(on: "plannedDay").contains { $0.name == "plannedDay_day" })
        }
    }

    func testRoundTripAndRangeReads() async throws {
        let store = try await WhoopStore.inMemory()
        var moved = entry("b", day: "2026-12-02", status: .moved)
        moved.movedFrom = "2026-12-01"
        moved.routineId = UUID()
        try await store.upsertPlannedDays([entry("a", day: "2026-11-30"), moved,
                                           entry("c", day: "2026-12-09", source: .walkPlan)])
        let week = try await store.plannedDays(from: "2026-11-30", to: "2026-12-06")
        XCTAssertEqual(week.map(\.id), ["a", "b"])
        XCTAssertEqual(week[1], moved)
        let walks = try await store.plannedDays(from: "2026-11-01", to: "2026-12-31", source: .walkPlan)
        XCTAssertEqual(walks.map(\.id), ["c"])
        let coach = try await store.plannedDays(source: .coach)
        XCTAssertEqual(coach.map(\.id), ["b", "a"])
        let c = try await store.plannedDay(id: "c")
        XCTAssertEqual(c?.source, .walkPlan)
    }

    func testUpsertReplacesAndDeleteRemoves() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.upsertPlannedDays([entry("a", day: "2026-11-30")])
        try await store.upsertPlannedDays([entry("a", day: "2026-11-30", status: .done)])
        let done = try await store.plannedDay(id: "a")
        XCTAssertEqual(done?.status, .done)
        try await store.deletePlannedDays(ids: ["a"])
        let gone = try await store.plannedDay(id: "a")
        XCTAssertNil(gone)
    }

    /// The import path: a second import of the same ids writes nothing and keeps the stored state.
    func testInsertMissingIsIdempotentAndNeverOverwrites() async throws {
        let store = try await WhoopStore.inMemory()
        let first = try await store.insertMissingPlannedDays([entry("a", day: "2026-11-30")])
        XCTAssertEqual(first, 1)
        try await store.upsertPlannedDays([entry("a", day: "2026-11-30", status: .done)])
        let second = try await store.insertMissingPlannedDays([entry("a", day: "2026-11-30"),
                                                               entry("b", day: "2026-12-01")])
        XCTAssertEqual(second, 1)
        let a = try await store.plannedDay(id: "a")
        XCTAssertEqual(a?.status, .done, "an import never rewinds a stored row")
        let b = try await store.plannedDay(id: "b")
        XCTAssertNotNil(b)
    }
}
