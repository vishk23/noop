import GRDB
import XCTest
@testable import WhoopStore

/// Which days a host's own SQL marks for the analysis (Android battery, testers' logs of 2026-12-03).
final class HostWriteTrackerTests: XCTestCase {
    private let day = 86_400 * 20_000
    private let device = "my-whoop"

    private func store() async throws -> WhoopStore {
        let store = try await WhoopStore.inMemory()
        try await store.upsertDevice(id: device, mac: nil, name: nil)
        return store
    }

    @discardableResult
    private func run(_ store: WhoopStore, _ sql: String, _ values: [(any DatabaseValueConvertible)?] = []) async throws -> Int {
        let arguments = values.map { $0?.databaseValue ?? .null }
        return try await store.registryWriter.write { db in
            var tracker = try HostWriteTracker(db, statements: [sql])
            try db.execute(sql: sql, arguments: StatementArguments(arguments))
            let changes = db.changesCount
            tracker.note(sql: sql, arguments: arguments, changes: changes)
            try tracker.finish(db)
            return changes
        }
    }

    private func revision(_ store: WhoopStore, at ts: Int) async throws -> AnalysisInputRevision {
        try await store.analysisInputRevision(deviceId: device, from: ts, to: ts)
    }

    private let insertHr = "INSERT OR IGNORE INTO `hrSample` (`deviceId`, `ts`, `bpm`, `synced`) VALUES (?, ?, ?, ?)"

    func testALiveHeartRateBatchMarksOnlyItsDay() async throws {
        let store = try await store()
        try await run(store, insertHr, [device, day, 60, 0])
        let today = try await revision(store, at: day)
        XCTAssertGreaterThan(today.inputRevision, 0)
        XCTAssertEqual(today.deviceRevision, 0)
        let yesterday = try await revision(store, at: day - 86_400)
        XCTAssertEqual(yesterday.inputRevision, 0)
        // The same row again changes nothing, so it marks nothing.
        try await run(store, insertHr, [device, day, 60, 0])
        let again = try await revision(store, at: day)
        XCTAssertEqual(again, today)
    }

    func testBatteryAndLastSeenMarkNothing() async throws {
        let store = try await store()
        try await run(store, "INSERT INTO pairedDevice (id, brand, model, sourceKind, capabilities, status, addedAt, lastSeenAt) "
                      + "VALUES ('my-whoop','WHOOP','4.0','liveBLE','hr','active',0,0) ON CONFLICT(id) DO NOTHING")
        let before = try await store.sensorWriteSeq()
        let battery = try await run(store, "INSERT OR IGNORE INTO `battery` (`deviceId`, `ts`, `soc`, `mv`, `charging`, `synced`) "
                                    + "VALUES (?, ?, ?, ?, ?, ?)", [device, day, 80, nil, nil, 0])
        XCTAssertEqual(battery, 1)
        let seen = try await run(store, "UPDATE pairedDevice SET lastSeenAt = ? WHERE id = ? AND status != 'archived'", [day, device])
        XCTAssertEqual(seen, 1)
        let after = try await store.sensorWriteSeq()
        XCTAssertEqual(before, after)
    }

    func testAnRrPromotionMarksItsOwnDay() async throws {
        let store = try await store()
        try await run(store, "INSERT INTO rrInterval (deviceId, ts, rrMs, seq) VALUES (?, ?, ?, ?)", [device, day, 900, 0])
        let before = try await revision(store, at: day)
        let sql = "UPDATE rrInterval SET srcChannel = ?, ord = ? WHERE deviceId = ? AND ts = ? AND rrMs = ? AND seq = ? "
            + "AND ((? = 5 AND srcChannel IS NULL))"
        let changes = try await run(store, sql, [5, 0, device, day, 900, 0, 5])
        XCTAssertEqual(changes, 1)
        let after = try await revision(store, at: day)
        XCTAssertGreaterThan(after.inputRevision, before.inputRevision)
        XCTAssertEqual(after.deviceRevision, 0)
    }

    func testAWindowUpdateMarksEveryDayItSpans() throws {
        let found = HostWriteTracker.samples(
            sql: "UPDATE rrInterval SET x = 1 WHERE deviceId = ? AND ts >= ? AND ts <= ?", verb: .update,
            arguments: [device.databaseValue, 10.databaseValue, 20.databaseValue])
        XCTAssertEqual(found?.0, device)
        XCTAssertEqual(found?.1, 10...20)
    }

    func testAWholeDeviceDeleteARekeyAndAnUnknownTableStillMarkTheDevice() async throws {
        for sql in ["DELETE FROM hrSample WHERE deviceId = 'my-whoop'",
                    "UPDATE OR IGNORE hrSample SET deviceId = 'other' WHERE deviceId = 'my-whoop'",
                    "INSERT INTO cursors (name, value) VALUES ('x', 1)"] {
            let store = try await store()
            try await run(store, insertHr, [device, day, 60, 0])
            try await run(store, sql)
            let mark = try await revision(store, at: day)
            XCTAssertGreaterThan(mark.deviceRevision, 0, sql)
        }
    }

    func testAnImportedNightMarksOnlyWhenItChanged() async throws {
        let store = try await store()
        let sql = "INSERT INTO sleepSession (deviceId, startTs, endTs, stagesJSON, userEdited) VALUES (?, ?, ?, ?, 0) "
            + "ON CONFLICT(deviceId, startTs) DO UPDATE SET endTs = excluded.endTs, stagesJSON = excluded.stagesJSON"
        try await run(store, sql, [device, day, day + 100, "[]"])
        let first = try await revision(store, at: day)
        XCTAssertGreaterThan(first.inputRevision, 0)
        // A repeated import writes the same night; a changed end is a change.
        try await run(store, sql, [device, day, day + 100, "[]"])
        let same = try await revision(store, at: day)
        XCTAssertEqual(same, first)
        try await run(store, sql, [device, day, day + 200, "[]"])
        let moved = try await revision(store, at: day)
        XCTAssertGreaterThan(moved.inputRevision, first.inputRevision)
        XCTAssertEqual(moved.deviceRevision, 0)
    }

    func testAnOrdinaryComputedNightIsOutputAndACorrectedOneIsInput() async throws {
        let store = try await store()
        let sql = "INSERT INTO sleepSession (deviceId, startTs, endTs, userEdited) VALUES (?, ?, ?, ?)"
        try await run(store, sql, [device + "-noop", day, day + 100, 0])
        let silent = try await store.analysisInputRevision(deviceId: device + "-noop", from: day, to: day)
        XCTAssertEqual(silent.inputRevision, 0)
        try await run(store, "UPDATE sleepSession SET userEdited = 1 WHERE startTs = ?", [day])
        let edited = try await store.analysisInputRevision(deviceId: device + "-noop", from: day, to: day)
        XCTAssertGreaterThan(edited.inputRevision, 0)
    }

    func testAWorkoutKeepsTheDaysButNotTheSkip() async throws {
        let store = try await store()
        let before = try await store.sensorWriteSeq()
        try await run(store, "INSERT INTO workout (deviceId, startTs, endTs, sport, source) VALUES (?, ?, ?, 'Run', 'manual')",
                      [device, day, day + 60])
        let after = try await store.sensorWriteSeq()
        XCTAssertGreaterThan(after, before)
        let mark = try await revision(store, at: day)
        XCTAssertEqual(mark.deviceRevision, 0)
        XCTAssertEqual(mark.inputRevision, 0)
    }

    /// Every table Android's data access writes is sorted on purpose; a new one would quietly mark everything again.
    func testEveryTableAndroidWritesIsClassified() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("android/app/src/main/java/com/noop/data/CoreWhoopDao.kt")
        guard let source = try? String(contentsOf: file, encoding: .utf8) else { throw XCTSkip("no Android sources here") }
        let known = HostWriteTracker.sampleTables.union(HostWriteTracker.passTables).union(HostWriteTracker.silentTables)
            .union(["sleepSession", "pairedDevice"])
        let regex = try NSRegularExpression(pattern: #""\s*((?:INSERT|UPDATE|DELETE)[^"]+)"#)
        var seen = 0
        for match in regex.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
            guard let r = Range(match.range(at: 1), in: source),
                  let target = HostWriteTracker.target(of: String(source[r])) else { continue }
            seen += 1
            XCTAssertTrue(known.contains(target.table), target.table)
        }
        XCTAssertGreaterThan(seen, 100)
    }
}
