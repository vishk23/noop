import XCTest
import GRDB
@testable import WhoopStore

/// The self-hosted push's append cursor without a rowid (`RawPushCursor`): a keyset sweep over the buckets
/// the insert log marks as changed since the last completed sweep. What the rowid cursor guaranteed must
/// still hold: every row is delivered, a late offload of an old timestamp is not stranded, and a cursor
/// saved by the rowid version carries over without sending everything again or skipping a row.
final class RawPushCursorTests: XCTestCase {
    private func path() throws -> String {
        let path = try CompactPushedStreamsTests.tempPath()
        addTeardownBlock { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }
        return path
    }

    private static let spec = RawPushCursor.spec(for: "rrInterval")!

    /// Runs sweeps to the end with page size `limit`, delivering every page; returns the delivered keys.
    private static func drain(_ db: Database, table: String = "rrInterval", device: String = "my-whoop",
                              from sweep: RawPushCursor.Sweep, limit: Int) throws -> (keys: [[DatabaseValue]], sweep: RawPushCursor.Sweep) {
        var sweep = sweep
        var keys: [[DatabaseValue]] = []
        let spec = RawPushCursor.spec(for: table)!
        for _ in 0..<1_000 {
            let page = try RawPushCursor.page(db, spec: spec, deviceId: device, sweep: sweep, limit: limit)
            sweep = page.sweep
            if page.rows.isEmpty { return (keys, sweep) }
            keys += page.rows.map { row in spec.keyColumns.map { row[$0] } }
        }
        XCTFail("the sweep never ended")
        return (keys, sweep)
    }

    private static func allKeys(_ db: Database, table: String = "rrInterval", device: String = "my-whoop") throws -> [[DatabaseValue]] {
        let spec = RawPushCursor.spec(for: table)!
        return try Row.fetchAll(db, sql: "SELECT \(spec.keyColumns.joined(separator: ", ")) FROM \(table) WHERE deviceId = ? ORDER BY \(spec.keyColumns.joined(separator: ", "))",
                                arguments: [device]).map { row in spec.keyColumns.map { row[$0] } }
    }

    /// A first sweep delivers every row of the device once, in key order, across pages of any size, and on
    /// both layouts: the old rowid table (a phone that had no room to convert) and the compact one.
    func testFirstSweepDeliversEveryRowOnceOnBothLayoutsWithIdenticalPages() async throws {
        let path = try path()
        try CompactPushedStreamsTests.makeV103Store(at: path)
        let queue = try DatabaseQueue(path: path)
        try WhoopStore.makeMigrator().migrate(queue, upTo: "v103-compact-stepSample")
        // The log and counter without the conversion (no room), then with it.
        try await queue.write { db in try CompactSampleLayout.migrate(db, table: "rrInterval", freeBytes: 1_000) }
        let rowidPages: [[[DatabaseValue]]] = try await queue.read { db in
            XCTAssertFalse(try CompactSampleLayout.isWithoutRowid(db, table: "rrInterval"))
            return try (1...4).map { limit in try Self.drain(db, from: .start, limit: limit).keys }
        }
        try await queue.write { db in try CompactSampleLayout.migrate(db, table: "rrInterval", freeBytes: nil) }
        try await queue.read { db in
            XCTAssertTrue(try CompactSampleLayout.isWithoutRowid(db, table: "rrInterval"))
            let all = try Self.allKeys(db)
            XCTAssertEqual(all.count, 12, "six timestamps, two R-R rows each")
            for limit in 1...4 {
                let compact = try Self.drain(db, from: .start, limit: limit).keys
                XCTAssertEqual(compact, all, "limit \(limit)")
                XCTAssertEqual(compact, rowidPages[limit - 1], "limit \(limit): pages differ between the layouts")
            }
        }
    }

    /// Nothing new: the next sweep is empty. A late offload of an OLD timestamp (below everything already
    /// sent) is delivered by the next sweep, with only its own bucket sent again, not the whole history.
    func testOldTimestampInsertedAfterASweepIsNotStranded() async throws {
        let path = try path()
        try CompactPushedStreamsTests.makeV103Store(at: path)
        let store = try await WhoopStore(path: path)
        try await store.registryWriter.write { db in
            let first = try Self.drain(db, from: .start, limit: 3)
            XCTAssertEqual(first.keys, try Self.allKeys(db))
            let idle = try Self.drain(db, from: first.sweep, limit: 3)
            XCTAssertEqual(idle.keys, [], "an idle sweep sends nothing")

            try db.execute(sql: "INSERT INTO rrInterval (deviceId, ts, rrMs, seq) VALUES ('my-whoop', 1, 700, 0)")
            let backfill = try Self.drain(db, from: idle.sweep, limit: 3)
            // Bucket 0 (ts 0 to 4095) holds ts 1 and the two rows at 4095; nothing else is sent again.
            XCTAssertEqual(backfill.keys, try Self.allKeys(db).filter { (($0[0].storage.value as? Int64) ?? 0) < 4096 })
            XCTAssertTrue(backfill.keys.contains([1.databaseValue, 700.databaseValue, 0.databaseValue]))
        }
    }

    /// Rows that land while a sweep is half done are not lost: one in a bucket the sweep already passed
    /// is picked up by the next sweep (started at once when the counter moved on), because a sweep only
    /// completes up to the counter it started from.
    func testRowsInsertedDuringASweepAreDeliveredByTheNextOne() async throws {
        let queue = try DatabaseQueue()
        try WhoopStore.makeMigrator().migrate(queue)
        try await queue.write { db in
            for ts in [100, 5_000, 9_000, 13_000] {
                try db.execute(sql: "INSERT INTO rrInterval (deviceId, ts, rrMs) VALUES ('my-whoop', ?, 800)", arguments: [ts])
            }
            let firstPage = try RawPushCursor.page(db, spec: Self.spec, deviceId: "my-whoop", sweep: .start, limit: 2)
            XCTAssertEqual(firstPage.rows.count, 2)
            // Lands behind the sweep (bucket 0) and ahead of it (bucket 4).
            try db.execute(sql: "INSERT INTO rrInterval (deviceId, ts, rrMs) VALUES ('my-whoop', 200, 800)")
            try db.execute(sql: "INSERT INTO rrInterval (deviceId, ts, rrMs) VALUES ('my-whoop', 17000, 800)")
            let rest = try Self.drain(db, from: firstPage.sweep, limit: 2)
            let delivered = firstPage.rows.map { row in Self.spec.keyColumns.map { row[$0] } } + rest.keys
            XCTAssertTrue(delivered.contains([200.databaseValue, 800.databaseValue, 0.databaseValue]))
            XCTAssertEqual(Set(delivered.map { "\($0)" }), Set(try Self.allKeys(db).map { "\($0)" }))
            XCTAssertEqual(try Self.drain(db, from: rest.sweep, limit: 2).keys, [], "everything was delivered")
        }
    }

    /// A cursor the rowid version saved (it had sent every row up to rowid R) carries over as a sweep that
    /// starts from R: every row with a rowid above R is delivered, and a bucket holding only rows at or
    /// below R is not sent again.
    func testARowidCursorCarriesOverWithoutSkippingOrResendingEverything() async throws {
        let path = try path()
        try CompactPushedStreamsTests.makeV103Store(at: path)
        // What the rowid cursor had sent: the first ten rows in rowid order.
        let (sentUpTo, unsent): (Int64, [[DatabaseValue]]) = try await DatabaseQueue(path: path).read { db in
            let cut = try Int64.fetchOne(db, sql: "SELECT rowid FROM rrInterval WHERE deviceId = 'my-whoop' ORDER BY rowid LIMIT 1 OFFSET 9")!
            let unsent = try Row.fetchAll(db, sql: "SELECT ts, rrMs, seq FROM rrInterval WHERE deviceId = 'my-whoop' AND rowid > ? ORDER BY ts, rrMs, seq",
                                          arguments: [cut]).map { Array($0.databaseValues) }
            return (cut, unsent)
        }
        XCTAssertFalse(unsent.isEmpty)
        let store = try await WhoopStore(path: path)
        try await store.registryWriter.read { db in
            let carried = try Self.drain(db, from: RawPushCursor.Sweep.carryingOver(rowid: sentUpTo), limit: 2)
            for row in unsent { XCTAssertTrue(carried.keys.contains(row), "skipped \(row)") }
            XCTAssertLessThan(carried.keys.count, try Self.allKeys(db).count, "a carried-over cursor sent everything again")
            // ts 10000 (bucket 2) was sent in full before the cut, so it does not come again.
            XCTAssertFalse(carried.keys.contains { $0[0] == 10_000.databaseValue })
        }
    }

    /// The page is a walk over the bucket log in key order joined to a range of the stream's key: no sort
    /// of the matching rows and no scan of the stream, which a first sweep over millions of rows needs.
    func testPageQueryWalksTheKeyWithoutASort() throws {
        let queue = try DatabaseQueue()
        try WhoopStore.makeMigrator().migrate(queue)
        try queue.read { db in
            for table in CompactPushedStreamsTests.pushed {
                let spec = RawPushCursor.spec(for: table)!
                for afterKey in [false, true] {
                    let sql = RawPushCursor.pageSQL(spec: spec, afterKey: afterKey)
                    let arguments = StatementArguments(RawPushCursor.pageArguments(
                        spec: spec, deviceId: "d", sweep: afterKey
                            ? RawPushCursor.Sweep(doneSeq: 0, targetSeq: 1, lastKey: spec.keyColumns.map { _ in 1.databaseValue })
                            : .start, limit: 5))
                    let plan = try Row.fetchAll(db, sql: "EXPLAIN QUERY PLAN " + sql, arguments: arguments)
                        .map { $0["detail"] as String }.joined(separator: " / ")
                    XCTAssertFalse(plan.contains("TEMP B-TREE"), "\(table): \(plan)")
                    XCTAssertFalse(plan.contains("SCAN s"), "\(table): \(plan)")
                }
            }
        }
    }

    /// A saved sweep is checked before use, as the rowid cursor was: a counter below it (a restored or
    /// replaced store) or a missing last row sends the push back to the start instead of skipping rows.
    func testASweepThatNoLongerMatchesTheStoreIsInvalid() throws {
        let queue = try DatabaseQueue()
        try WhoopStore.makeMigrator().migrate(queue)
        try queue.write { db in
            try db.execute(sql: "INSERT INTO rrInterval (deviceId, ts, rrMs) VALUES ('my-whoop', 100, 800), ('my-whoop', 200, 800)")
            let page = try RawPushCursor.page(db, spec: Self.spec, deviceId: "my-whoop", sweep: .start, limit: 1)
            XCTAssertTrue(try RawPushCursor.isValid(db, spec: Self.spec, deviceId: "my-whoop", sweep: page.sweep))
            XCTAssertTrue(try RawPushCursor.isValid(db, spec: Self.spec, deviceId: "my-whoop", sweep: .start))
            XCTAssertFalse(try RawPushCursor.isValid(db, spec: Self.spec, deviceId: "my-whoop", sweep: .carryingOver(rowid: 3)),
                           "a cursor beyond this store's counter")
            try db.execute(sql: "DELETE FROM rrInterval WHERE ts = 100")
            XCTAssertFalse(try RawPushCursor.isValid(db, spec: Self.spec, deviceId: "my-whoop", sweep: page.sweep),
                           "the last delivered row is gone")
        }
    }
}
