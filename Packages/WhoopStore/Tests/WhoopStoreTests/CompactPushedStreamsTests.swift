import XCTest
import GRDB
@testable import WhoopStore

/// v106 to v113 rebuild the eight push-paged raw streams without a rowid, the part `CompactSampleLayout`
/// first left alone because the self-hosted push paged them by rowid. The fixture is a store at v103 with
/// rows in all eight, inserted out of key order under two device ids, with NULLs in the nullable columns,
/// several rows on one timestamp where the key is wider than `(deviceId, ts)` (`rrInterval`, `event`), and
/// a deleted row.
final class CompactPushedStreamsTests: XCTestCase {
    static let lastPartOneMigration = "v103-compact-stepSample"
    static let pushed = ["spo2Sample", "respSample", "battery", "event", "hrSample", "skinTempSample",
                         "gravitySample", "rrInterval"]

    static func tempPath() throws -> String {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("compact-push-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("whoop.sqlite").path
    }

    private func path() throws -> String {
        let path = try Self.tempPath()
        addTeardownBlock { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }
        return path
    }

    /// One row per table at `ts` for `device`; `rrInterval` and `event` get a second row on the same `ts`.
    static func insertRows(_ db: Database, device: String, ts: Int) throws {
        try db.execute(sql: "INSERT INTO hrSample (deviceId, ts, bpm) VALUES (?, ?, ?)", arguments: [device, ts, 50 + ts % 40])
        try db.execute(sql: "INSERT INTO rrInterval (deviceId, ts, rrMs, seq, ord, srcChannel, tsSuspect) VALUES (?, ?, ?, ?, ?, ?, ?)",
                       arguments: [device, ts, 900, 0, ts % 2 == 0 ? nil : 1, 5, nil])
        try db.execute(sql: "INSERT INTO rrInterval (deviceId, ts, rrMs, seq, ord, srcChannel, tsSuspect) VALUES (?, ?, ?, ?, ?, ?, ?)",
                       arguments: [device, ts, 880, 1, 2, nil, 1])
        try db.execute(sql: "INSERT INTO event (deviceId, ts, kind, payloadJSON) VALUES (?, ?, 'wrist', '{}')", arguments: [device, ts])
        try db.execute(sql: "INSERT INTO event (deviceId, ts, kind, payloadJSON) VALUES (?, ?, 'charge', '{\"on\":1}')", arguments: [device, ts])
        try db.execute(sql: "INSERT INTO battery (deviceId, ts, soc, mv, charging) VALUES (?, ?, ?, ?, ?)",
                       arguments: [device, ts, ts % 3 == 0 ? nil : 55.5, 3900, ts % 2 == 0 ? nil : true])
        try db.execute(sql: "INSERT INTO spo2Sample (deviceId, ts, red, ir) VALUES (?, ?, ?, ?)", arguments: [device, ts, 1000 + ts, 2000 + ts])
        try db.execute(sql: "INSERT INTO skinTempSample (deviceId, ts, raw, aux1Raw, aux2Raw) VALUES (?, ?, ?, ?, ?)",
                       arguments: [device, ts, 3000 + ts, ts % 2 == 0 ? nil : 7, nil])
        try db.execute(sql: "INSERT INTO respSample (deviceId, ts, raw) VALUES (?, ?, ?)", arguments: [device, ts, ts * 2])
        try db.execute(sql: "INSERT INTO gravitySample (deviceId, ts, x, y, z, dynAccel) VALUES (?, ?, ?, ?, ?, ?)",
                       arguments: [device, ts, 0.5, -0.25, 1.0 / 3.0, ts % 2 == 0 ? nil : 0.125])
    }

    /// Timestamps out of order and across several 4096-second buckets, so rowid order is not key order.
    static let fixtureStamps: [(String, Int)] = [
        ("my-whoop", 10_000), ("my-whoop", 2_000), ("whoop-OTHER", 5_000), ("my-whoop", 9_000),
        ("whoop-OTHER", 100), ("my-whoop", 20_000), ("my-whoop", 4_100), ("my-whoop", 4_095),
    ]

    static func makeV103Store(at path: String) throws {
        let queue = try DatabaseQueue(path: path)
        try WhoopStore.makeMigrator().migrate(queue, upTo: lastPartOneMigration)
        try queue.write { db in
            for (device, ts) in fixtureStamps { try insertRows(db, device: device, ts: ts) }
            // A deleted row leaves the highest rowid above the row count, as on a real store.
            try insertRows(db, device: "my-whoop", ts: 30_000)
            for table in pushed {
                try db.execute(sql: "DELETE FROM \(table) WHERE deviceId = 'my-whoop' AND ts = 2000")
            }
        }
    }

    static func snapshot(_ db: Database, _ table: String) throws -> [[DatabaseValue]] {
        let key = try db.primaryKey(table).columns.map { "\"\($0)\"" }.joined(separator: ", ")
        return try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY \(key)").map { Array($0.databaseValues) }
    }

    static func columns(_ db: Database, _ table: String) throws -> [[DatabaseValue]] {
        try Row.fetchAll(db, sql: "SELECT cid, name, type, \"notnull\", dflt_value, pk FROM pragma_table_info(?)",
                         arguments: [table]).map { Array($0.databaseValues) }
    }

    func testMigrationKeepsEveryRowColumnKeyAndIndexOfThePushedStreamsAndDropsTheRowid() async throws {
        let path = try path()
        try Self.makeV103Store(at: path)
        struct Before { var rows: [String: [[DatabaseValue]]] = [:]; var columns: [String: [[DatabaseValue]]] = [:]
                        var keys: [String: [String]] = [:]; var frontier: [String: Int] = [:] }
        let before: Before = try await DatabaseQueue(path: path).read { db in
            var out = Before()
            for table in Self.pushed {
                out.rows[table] = try Self.snapshot(db, table)
                out.columns[table] = try Self.columns(db, table)
                out.keys[table] = try db.primaryKey(table).columns
                out.frontier[table] = try Int.fetchOne(db, sql: "SELECT MAX(rowid) FROM \(table)")
            }
            return out
        }
        let store = try await WhoopStore(path: path)
        try await store.registryWriter.read { db in
            for table in Self.pushed {
                XCTAssertTrue(try CompactSampleLayout.isWithoutRowid(db, table: table), table)
                XCTAssertEqual(try Self.snapshot(db, table), before.rows[table], "\(table): rows changed")
                XCTAssertEqual(try Self.columns(db, table), before.columns[table], "\(table): columns changed")
                XCTAssertEqual(try db.primaryKey(table).columns, before.keys[table], "\(table): key changed")
                XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT inserted FROM rawStreamCounter WHERE tableName = ?",
                                                arguments: [table]), before.frontier[table], table)
                XCTAssertThrowsError(try Int.fetchOne(db, sql: "SELECT rowid FROM \(table)"), table)
            }
            // The explicit R-R index the fingerprint's channel counts use comes along.
            XCTAssertEqual(try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = 'rrInterval' AND sql IS NOT NULL"),
                           ["rrInterval_source_suspect"])
            XCTAssertEqual(try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations WHERE identifier LIKE 'v1__-compact-%' AND identifier >= 'v104' ORDER BY identifier"),
                           ["v106-compact-spo2Sample", "v107-compact-respSample", "v108-compact-battery",
                            "v109-compact-event", "v110-compact-hrSample", "v111-compact-skinTempSample",
                            "v112-compact-gravitySample", "v113-compact-rrInterval"])
            XCTAssertEqual(try String.fetchOne(db, sql: "PRAGMA integrity_check"), "ok")
        }
        // The fingerprint reads the counter, seeded with the rowid frontier it read before: same values.
        let fingerprint = try await store.analysisFingerprint()
        for (key, table) in [("r", "rrInterval"), ("x", "respSample"), ("g", "gravitySample"), ("e", "event"),
                             ("o", "spo2Sample"), ("t", "skinTempSample")] {
            XCTAssertTrue(fingerprint.contains("|\(key)\(before.frontier[table] ?? 0)|"), "\(table): \(fingerprint)")
        }
        let estimates = try await store.storageRowEstimates()
        XCTAssertEqual(estimates["hr"], before.frontier["hrSample"])
    }

    /// The same dedupe after the migration on both write paths, and the counter moved only by a real insert.
    func testDedupeAndCounterOfThePushedStreamsAfterMigration() async throws {
        let path = try path()
        try Self.makeV103Store(at: path)
        let store = try await WhoopStore(path: path)
        try await store.registryWriter.write { db in
            let before = try Int.fetchOne(db, sql: "SELECT inserted FROM rawStreamCounter WHERE tableName = 'rrInterval'")
            try db.execute(sql: "INSERT OR IGNORE INTO rrInterval (deviceId, ts, rrMs, seq) VALUES ('my-whoop', 10000, 900, 0)")
            XCTAssertEqual(db.changesCount, 0)
            try db.execute(sql: "INSERT INTO hrSample (deviceId, ts, bpm) VALUES ('my-whoop', 10000, 99) ON CONFLICT(deviceId, ts) DO NOTHING")
            XCTAssertEqual(db.changesCount, 0)
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT bpm FROM hrSample WHERE deviceId = 'my-whoop' AND ts = 10000"), 50 + 10_000 % 40)
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT inserted FROM rawStreamCounter WHERE tableName = 'rrInterval'"), before)
            try db.execute(sql: "INSERT OR IGNORE INTO rrInterval (deviceId, ts, rrMs, seq) VALUES ('my-whoop', 10000, 900, 2)")
            XCTAssertEqual(db.changesCount, 1, "a new seq on a taken timestamp is a new row, and the trigger adds no changes")
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT inserted FROM rawStreamCounter WHERE tableName = 'rrInterval'"), before.map { $0 + 1 })
            XCTAssertThrowsError(try db.execute(sql: "INSERT INTO event (deviceId, ts, kind, payloadJSON) VALUES ('my-whoop', 10000, 'wrist', '{}')"))
        }
    }

    /// One migration per table: an interrupted one rolls back whole, and the next open converts only the
    /// tables still left, keeping what earlier migrations already did.
    func testAnInterruptedPushedConversionRedoesOnlyThatTable() async throws {
        let path = try path()
        try Self.makeV103Store(at: path)
        do {
            let queue = try DatabaseQueue(path: path)
            try WhoopStore.makeMigrator().migrate(queue, upTo: "v111-compact-skinTempSample")
            let gravityBefore = try await queue.read { try Self.snapshot($0, "gravitySample") }
            struct Killed: Error {}
            XCTAssertThrowsError(try queue.inTransaction { db in
                try CompactSampleLayout.migrate(db, table: "gravitySample", freeBytes: nil)
                throw Killed()
            })
            try await queue.read { db in
                XCTAssertTrue(try CompactSampleLayout.isWithoutRowid(db, table: "skinTempSample"))
                XCTAssertFalse(try CompactSampleLayout.isWithoutRowid(db, table: "gravitySample"))
                XCTAssertEqual(try Self.snapshot(db, "gravitySample"), gravityBefore)
                XCTAssertNil(try Int.fetchOne(db, sql: "SELECT inserted FROM rawStreamCounter WHERE tableName = 'gravitySample'"))
                XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM rawStreamBucket WHERE tableName = 'gravitySample'"), 0)
                XCTAssertFalse(try db.tableExists("gravitySample_compact"))
            }
        }
        let store = try await WhoopStore(path: path)
        try await store.registryWriter.read { db in
            for table in Self.pushed { XCTAssertTrue(try CompactSampleLayout.isWithoutRowid(db, table: table), table) }
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM gravitySample"), Self.fixtureStamps.count)
        }
    }

    /// The insert log the push pages by: one row per stream, device and 4096-second bucket, holding the
    /// insert sequence of the latest row that landed in it. Seeded from the rowids the conversion drops
    /// (the counter continues the same numbering), raised by every insert and by a row moved to another
    /// device (the one-WHOOP fold), so a row can never sit in a bucket older than the push has seen.
    func testBucketLogIsSeededFromTheRowidsAndRaisedByInsertsAndMoves() async throws {
        let path = try path()
        try Self.makeV103Store(at: path)
        let expected: [[DatabaseValue]] = try await DatabaseQueue(path: path).read { db in
            try Row.fetchAll(db, sql: """
                SELECT deviceId, ts >> 12 AS bucket, MAX(rowid) AS seq FROM hrSample
                GROUP BY deviceId, ts >> 12 ORDER BY deviceId, bucket
                """).map { Array($0.databaseValues) }
        }
        let store = try await WhoopStore(path: path)
        try await store.registryWriter.write { db in
            XCTAssertEqual(try Row.fetchAll(db, sql: """
                SELECT deviceId, bucket, seq FROM rawStreamBucket WHERE tableName = 'hrSample' ORDER BY deviceId, bucket
                """).map { Array($0.databaseValues) }, expected)
            func seq(_ device: String, _ bucket: Int) throws -> Int? {
                try Int.fetchOne(db, sql: "SELECT seq FROM rawStreamBucket WHERE tableName = 'hrSample' AND deviceId = ? AND bucket = ?",
                                 arguments: [device, bucket])
            }
            // A late offload of an OLD timestamp raises that old bucket to the newest sequence.
            try db.execute(sql: "INSERT INTO hrSample (deviceId, ts, bpm) VALUES ('my-whoop', 2001, 70)")
            let counter = try Int.fetchOne(db, sql: "SELECT inserted FROM rawStreamCounter WHERE tableName = 'hrSample'")
            XCTAssertEqual(try seq("my-whoop", 0), counter)
            // An ignored duplicate changes nothing.
            let bucketOf9000 = try seq("my-whoop", 9000 >> 12)
            try db.execute(sql: "INSERT OR IGNORE INTO hrSample (deviceId, ts, bpm) VALUES ('my-whoop', 9000, 70)")
            XCTAssertEqual(try seq("my-whoop", 9000 >> 12), bucketOf9000)
            XCTAssertLessThan(bucketOf9000 ?? .max, counter ?? 0)
            // The fold moves rows by UPDATE: the target device's bucket is raised too.
            try db.execute(sql: "UPDATE OR IGNORE hrSample SET deviceId = 'my-whoop' WHERE deviceId = 'whoop-OTHER' AND ts = 5000")
            let afterMove = try Int.fetchOne(db, sql: "SELECT inserted FROM rawStreamCounter WHERE tableName = 'hrSample'")
            XCTAssertEqual(try seq("my-whoop", 5000 >> 12), afterMove)
            XCTAssertGreaterThan(afterMove ?? 0, counter ?? 0)
        }
    }

    /// The one-WHOOP fold moves a compact stream with a wider key (several R-R rows on one timestamp) in
    /// key chunks, the canonical row wins a clash, and the push of the canonical device delivers the moved
    /// rows even though it had completed a sweep over those hours before the fold.
    func testFoldMovesAWideKeyStreamAndThePushDeliversTheMovedRows() throws {
        let queue = try DatabaseQueue()
        try WhoopStore.makeMigrator().migrate(queue)
        let spec = RawPushCursor.spec(for: "rrInterval")!
        let completed: RawPushCursor.Sweep = try queue.write { db in
            XCTAssertTrue(try CompactSampleLayout.isWithoutRowid(db, table: "rrInterval"))
            try db.execute(sql: "INSERT INTO rrInterval (deviceId, ts, rrMs, seq, ord) VALUES ('my-whoop', 100, 800, 0, 9)")
            for (ts, rrMs, seq) in [(100, 800, 0), (100, 810, 1), (101, 700, 0), (101, 720, 1), (102, 650, 0)] {
                try db.execute(sql: "INSERT INTO rrInterval (deviceId, ts, rrMs, seq, ord) VALUES ('whoop-OLD', ?, ?, ?, 1)",
                               arguments: [ts, rrMs, seq])
            }
            // The canonical device's push is up to date before the fold.
            var sweep = RawPushCursor.Sweep.start
            while true {
                let page = try RawPushCursor.page(db, spec: spec, deviceId: "my-whoop", sweep: sweep, limit: 10)
                sweep = page.sweep
                if page.rows.isEmpty { break }
            }
            return sweep
        }
        var moved: [Int] = []
        while true {
            let n = try WhoopRowFold.moveChunk(writer: queue, table: "rrInterval", from: "whoop-OLD", to: "my-whoop", chunkSize: 2)
            if n == 0 { break }
            moved.append(n)
            XCTAssertLessThan(moved.count, 10, "the fold does not terminate")
        }
        try queue.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT deviceId, ts, rrMs, seq, ord FROM rrInterval ORDER BY ts, rrMs, seq")
            XCTAssertEqual(Set(rows.map { $0["deviceId"] as String }), ["my-whoop"])
            XCTAssertEqual(rows.count, 5)
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT ord FROM rrInterval WHERE ts = 100 AND rrMs = 800"), 9,
                           "the canonical row wins the clash")
            var delivered: [[DatabaseValue]] = []
            var sweep = completed
            while true {
                let page = try RawPushCursor.page(db, spec: spec, deviceId: "my-whoop", sweep: sweep, limit: 2)
                sweep = page.sweep
                if page.rows.isEmpty { break }
                delivered += page.rows.map { row in spec.keyColumns.map { row[$0] } }
            }
            for key in [[100, 810, 1], [101, 700, 0], [101, 720, 1], [102, 650, 0]] {
                XCTAssertTrue(delivered.contains(key.map { $0.databaseValue }), "moved row \(key) not delivered")
            }
        }
    }
}
