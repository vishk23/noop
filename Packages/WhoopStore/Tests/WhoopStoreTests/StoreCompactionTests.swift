import GRDB
#if canImport(SQLite3)
import SQLite3
#endif
import WhoopProtocol
import XCTest
@testable import WhoopStore

/// The nightly compaction (`StoreCompaction`): a VACUUM that runs only when it gives a worthwhile amount of
/// space back, only when the volume has room for it, never beside another writer, and never changes a row.
final class StoreCompactionTests: XCTestCase {

    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("compaction-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func fileBytes(_ path: String) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: path)[.size]) as? NSNumber)?.int64Value ?? 0
    }

    /// Small thresholds so a test store of a few megabytes qualifies; the standard policy is tested apart.
    private let testPolicy = StoreCompaction.Policy(minimumFreeFraction: 0.15, minimumFreeBytes: 1_048_576,
                                                    reserveBytes: 0)
    private let plentyOfDisk: (Database) -> Int64? = { _ in Int64.max / 4 }

    /// A real store (every migration) with a stream and a padding table, three quarters of the padding
    /// deleted, so about two thirds of the file is free pages.
    private func storeWithFreedPages(in dir: URL) async throws -> (WhoopStore, String) {
        let path = dir.appendingPathComponent("whoop.sqlite").path
        let store = try await WhoopStore(path: path)
        _ = try await store.insert(Streams(hr: (0..<3_000).map { HRSample(ts: 1_760_000_000 + $0, bpm: 50 + $0 % 60) }),
                                   deviceId: "my-whoop")
        let payload = Data(repeating: 0x5A, count: 4_096)
        try await store.registryWriter.write { db in
            try db.execute(sql: "CREATE TABLE padding (id INTEGER PRIMARY KEY, blob BLOB)")
            for _ in 0..<2_000 { try db.execute(sql: "INSERT INTO padding (blob) VALUES (?)", arguments: [payload]) }
        }
        try await store.registryWriter.write { db in try db.execute(sql: "DELETE FROM padding WHERE id % 4 != 0") }
        try await store.checkpointWAL()
        return (store, path)
    }

    private func digest(_ writer: some DatabaseReader) throws -> [String: StoreContentDigest.Table] {
        try writer.read { db in try StoreContentDigest.tables(db, includeRowid: true) }
    }

    // MARK: - Compacts, and keeps every row

    func testAStoreWithFreedPagesShrinksAndEveryRowSurvives() async throws {
        let (store, path) = try await storeWithFreedPages(in: try scratch())
        let before = try digest(store.registryWriter)
        let bytesBefore = fileBytes(path)

        let report = StoreCompaction.run(store.registryWriter, policy: testPolicy, diskFreeBytes: plentyOfDisk)

        XCTAssertEqual(report.outcome, .compacted, report.error ?? "")
        XCTAssertEqual(report.fileBytesBefore, bytesBefore)
        XCTAssertLessThan(report.fileBytesAfter, bytesBefore / 2, "the freed pages left the file")
        XCTAssertEqual(report.fileBytesAfter, fileBytes(path) + fileBytes(path + "-wal"))
        XCTAssertGreaterThan(report.freeListBytes, 0)
        XCTAssertTrue(report.walTruncated)
        XCTAssertEqual(fileBytes(path + "-wal"), 0, "the write-ahead log is truncated afterwards")
        let after = try digest(store.registryWriter)
        XCTAssertEqual(after, before, "every table, every row, every rowid: the same")
        XCTAssertEqual(after["hrSample"]?.rows, 3_000)
        XCTAssertEqual(after["padding"]?.rows, 500)
        let (integrity, freelist) = try await store.registryWriter.read { db in
            (try String.fetchAll(db, sql: "PRAGMA integrity_check"),
             try Int.fetchOne(db, sql: "PRAGMA freelist_count") ?? -1)
        }
        XCTAssertEqual(integrity, ["ok"])
        XCTAssertEqual(freelist, 0)
    }

    /// The store's own connections keep temporary data in memory (`temp_store = MEMORY`). A VACUUM builds
    /// the whole compacted database as a temporary database first, so under that setting it would hold the
    /// entire store in memory (measured: 909 MB of resident memory for an 821 MB result, against 182 MB with
    /// the temporary copy on disk), which no phone grants a background task. It runs with the copy on disk,
    /// in the directory asked for, and the connection gets its setting back afterwards.
    func testTheVacuumKeepsItsTemporaryCopyOnDiskAndRestoresTheSetting() async throws {
        let dir = try scratch()
        let (store, _) = try await storeWithFreedPages(in: dir)
        var during: (Int, String)?
        let report = StoreCompaction.run(store.registryWriter, policy: testPolicy, diskFreeBytes: plentyOfDisk,
                                         temporaryDirectory: dir.path,
                                         willVacuum: { db in
                                             during = (try Int.fetchOne(db, sql: "PRAGMA temp_store") ?? -1,
                                                       try String.fetchOne(db, sql: "PRAGMA temp_store_directory") ?? "")
                                         })
        XCTAssertEqual(report.outcome, .compacted, report.error ?? "")
        XCTAssertEqual(during?.0, 1, "FILE while the VACUUM runs")
        XCTAssertEqual(during?.1, dir.path, "in the directory asked for, beside the store")
        let after = try await store.registryWriter.writeWithoutTransaction { db in
            try Int.fetchOne(db, sql: "PRAGMA temp_store")
        }
        XCTAssertEqual(after, 2, "the writer's MEMORY setting is back")
    }

    /// A table without an INTEGER PRIMARY KEY keeps its rowids through a VACUUM when it has an index (every
    /// keyed table: the key's autoindex). The rowid is part of what must not change.
    func testRowidsOfAnIndexedTableWithoutIntegerKeySurvive() async throws {
        let (store, _) = try await storeWithFreedPages(in: try scratch())
        try await store.registryWriter.write { db in
            try db.execute(sql: "CREATE TABLE keyed (k TEXT PRIMARY KEY, v INTEGER)")
            for i in 0..<400 { try db.execute(sql: "INSERT INTO keyed (k, v) VALUES (?, ?)", arguments: ["k\(i)", i]) }
            try db.execute(sql: "DELETE FROM keyed WHERE v % 3 = 0")
        }
        let before = try await store.registryWriter.read { db in
            try [Int](Int.fetchAll(db, sql: "SELECT rowid FROM keyed ORDER BY rowid"))
        }
        let report = StoreCompaction.run(store.registryWriter, policy: testPolicy, diskFreeBytes: plentyOfDisk)
        XCTAssertEqual(report.outcome, .compacted, report.error ?? "")
        let after = try await store.registryWriter.read { db in
            try [Int](Int.fetchAll(db, sql: "SELECT rowid FROM keyed ORDER BY rowid"))
        }
        XCTAssertEqual(after, before)
    }

    /// SQLite's VACUUM renumbers the rowids of a table with neither an INTEGER PRIMARY KEY nor any index
    /// (shown here on a plain connection), so a store holding such a table with gaps in its rowids is not
    /// compacted: it reports why and changes nothing.
    func testATableWhoseRowidsAVacuumWouldRenumberStopsTheCompaction() async throws {
        let dir = try scratch()
        // The SQLite behaviour the guard exists for.
        let plain = try DatabaseQueue(path: dir.appendingPathComponent("plain.sqlite").path)
        try await plain.write { db in
            try db.execute(sql: "CREATE TABLE bare (v INTEGER)")
            for i in 0..<10 { try db.execute(sql: "INSERT INTO bare (v) VALUES (?)", arguments: [i]) }
            try db.execute(sql: "DELETE FROM bare WHERE v < 5")
        }
        try await plain.vacuum()
        let renumbered = try await plain.read { db in try Int.fetchAll(db, sql: "SELECT rowid FROM bare ORDER BY rowid") }
        XCTAssertEqual(renumbered, [1, 2, 3, 4, 5], "plain VACUUM renumbers an unindexed rowid table")

        let (store, path) = try await storeWithFreedPages(in: dir)
        try await store.registryWriter.write { db in
            try db.execute(sql: "CREATE TABLE bare (v INTEGER)")
            for i in 0..<10 { try db.execute(sql: "INSERT INTO bare (v) VALUES (?)", arguments: [i]) }
            try db.execute(sql: "DELETE FROM bare WHERE v < 5")
        }
        try await store.checkpointWAL()
        let bytesBefore = fileBytes(path)
        let report = StoreCompaction.run(store.registryWriter, policy: testPolicy, diskFreeBytes: plentyOfDisk)
        XCTAssertEqual(report.outcome, .rowidsAtRisk)
        XCTAssertEqual(report.error, "bare")
        XCTAssertEqual(fileBytes(path), bytesBefore)
        let rowids = try await store.registryWriter.read { db in
            try Int.fetchAll(db, sql: "SELECT rowid FROM bare ORDER BY rowid")
        }
        XCTAssertEqual(rowids, [6, 7, 8, 9, 10])
    }

    /// The same unindexed table with rowids 1 to n has nothing to renumber, so it does not hold the
    /// compaction back.
    func testAnUnindexedTableWithoutGapsDoesNotStopTheCompaction() async throws {
        let (store, _) = try await storeWithFreedPages(in: try scratch())
        try await store.registryWriter.write { db in
            try db.execute(sql: "CREATE TABLE bare (v INTEGER)")
            for i in 0..<10 { try db.execute(sql: "INSERT INTO bare (v) VALUES (?)", arguments: [i]) }
        }
        let report = StoreCompaction.run(store.registryWriter, policy: testPolicy, diskFreeBytes: plentyOfDisk)
        XCTAssertEqual(report.outcome, .compacted, report.error ?? "")
    }

    // MARK: - Skips

    func testAStoreWithFewFreePagesIsLeftAlone() async throws {
        let dir = try scratch()
        let path = dir.appendingPathComponent("whoop.sqlite").path
        let store = try await WhoopStore(path: path)
        _ = try await store.insert(Streams(hr: (0..<3_000).map { HRSample(ts: 1_760_000_000 + $0, bpm: 60) }),
                                   deviceId: "my-whoop")
        try await store.checkpointWAL()
        let bytesBefore = fileBytes(path)
        var vacuumed = false
        let report = StoreCompaction.run(store.registryWriter, policy: testPolicy, diskFreeBytes: plentyOfDisk,
                                         willVacuum: { _ in vacuumed = true })
        XCTAssertEqual(report.outcome, .fewFreePages)
        XCTAssertFalse(vacuumed)
        XCTAssertEqual(report.fileBytesAfter, report.fileBytesBefore)
        XCTAssertEqual(fileBytes(path), bytesBefore)
    }

    /// Both halves of the threshold must hold: a fifth of a small file is not worth a rewrite of the store
    /// under the standard policy's 200 MiB floor, and 200 MiB of a store many times larger is under 15 %.
    func testTheStandardPolicyNeedsAFractionAndAnAbsoluteAmount() {
        let policy = StoreCompaction.Policy.standard
        let mib: Int64 = 1_048_576
        XCTAssertFalse(policy.isWorthIt(freeListBytes: 100 * mib, fileBytes: 400 * mib), "25 % but only 100 MiB")
        XCTAssertFalse(policy.isWorthIt(freeListBytes: 300 * mib, fileBytes: 3_000 * mib), "300 MiB but 10 %")
        XCTAssertTrue(policy.isWorthIt(freeListBytes: 300 * mib, fileBytes: 1_500 * mib), "300 MiB and 20 %")
        // The owner's store after the WITHOUT ROWID migrations: 5.85 GB of which about 2.2 GB free.
        XCTAssertTrue(policy.isWorthIt(freeListBytes: 2_190_000_000, fileBytes: 5_850_000_000))
    }

    /// The VACUUM writes the compacted store twice beside the old file (its temporary copy and the
    /// write-ahead log), so it needs twice the live data plus the reserve free; one byte less and it does
    /// not start.
    func testWithoutRoomOnTheVolumeNothingRuns() async throws {
        let (store, path) = try await storeWithFreedPages(in: try scratch())
        let policy = StoreCompaction.Policy(minimumFreeFraction: 0.15, minimumFreeBytes: 1_048_576,
                                            reserveBytes: 4_096)
        let live = try await store.registryWriter.read { db -> Int64 in
            let pageSize = try Int64.fetchOne(db, sql: "PRAGMA page_size") ?? 0
            let pages = try Int64.fetchOne(db, sql: "PRAGMA page_count") ?? 0
            let free = try Int64.fetchOne(db, sql: "PRAGMA freelist_count") ?? 0
            return (pages - free) * pageSize
        }
        let bytesBefore = fileBytes(path)
        let tight = StoreCompaction.run(store.registryWriter, policy: policy,
                                        diskFreeBytes: { _ in 2 * live + 4_096 - 1 })
        XCTAssertEqual(tight.outcome, .noDiskRoom)
        XCTAssertEqual(tight.liveBytes, live)
        XCTAssertEqual(tight.diskFreeBytes, 2 * live + 4_096 - 1)
        XCTAssertEqual(fileBytes(path), bytesBefore)

        let unknown = StoreCompaction.run(store.registryWriter, policy: policy, diskFreeBytes: { _ in nil })
        XCTAssertEqual(unknown.outcome, .noDiskRoom, "a volume that does not say how much is free is not assumed to have room")

        let enough = StoreCompaction.run(store.registryWriter, policy: policy,
                                         diskFreeBytes: { _ in 2 * live + 4_096 })
        XCTAssertEqual(enough.outcome, .compacted, enough.error ?? "")
    }

    func testAStoreWithoutAFileIsLeftAlone() async throws {
        let store = try await WhoopStore.inMemory()
        let report = StoreCompaction.run(store.registryWriter, policy: testPolicy, diskFreeBytes: plentyOfDisk)
        XCTAssertEqual(report.outcome, .noFile)
    }

    // MARK: - Other writers, interruption

    /// Another connection on the same file (on iOS the strap's backfill store has its own pool) holds the
    /// write lock: the compaction gives up after the busy timeout, reports it and leaves the store as it was.
    func testAnotherWriterOnTheFileMakesTheCompactionStandDown() async throws {
        let (store, path) = try await storeWithFreedPages(in: try scratch())
        let before = try digest(store.registryWriter)
        var config = Configuration()
        config.busyMode = .timeout(0.2)
        let pool = try DatabasePool(path: path, configuration: config)
        var holder = Configuration()
        holder.allowsUnsafeTransactions = true
        let other = try DatabaseQueue(path: path, configuration: holder)
        try other.inDatabase { db in try db.execute(sql: "BEGIN IMMEDIATE; INSERT INTO padding (blob) VALUES (x'00')") }

        let report = StoreCompaction.run(pool, policy: testPolicy, diskFreeBytes: plentyOfDisk)
        XCTAssertEqual(report.outcome, .busy, report.error ?? "")
        try other.inDatabase { db in try db.execute(sql: "ROLLBACK") }
        XCTAssertEqual(try digest(pool), before)

        let again = StoreCompaction.run(pool, policy: testPolicy, diskFreeBytes: plentyOfDisk)
        XCTAssertEqual(again.outcome, .compacted, again.error ?? "")
        XCTAssertEqual(try digest(pool), before)
    }

    /// A VACUUM stopped part way (iOS ends the background task, Android unplugs the charger and
    /// `interruptCompaction` interrupts the statement; a full disk fails it the same way) rolls back as one
    /// transaction: every row is there, the file passes integrity_check, it takes writes, and a later
    /// compaction finishes the job. The progress handler interrupts it exactly as `sqlite3_interrupt` would.
    func testAnInterruptedVacuumLeavesTheStoreWholeAndUsable() async throws {
        let (store, path) = try await storeWithFreedPages(in: try scratch())
        let before = try digest(store.registryWriter)
        let report = StoreCompaction.run(store.registryWriter, policy: testPolicy, diskFreeBytes: plentyOfDisk,
                                         willVacuum: { db in
                                             // Interrupt after some thousands of VM steps, mid-copy.
                                             sqlite3_progress_handler(db.sqliteConnection, 5_000, { _ in 1 }, nil)
                                         })
        try await store.registryWriter.writeWithoutTransaction { db in
            sqlite3_progress_handler(db.sqliteConnection, 0, nil, nil)
        }
        XCTAssertEqual(report.outcome, .interrupted, report.error ?? "")
        XCTAssertEqual(report.fileBytesAfter, report.fileBytesBefore)
        XCTAssertEqual(try digest(store.registryWriter), before)
        XCTAssertNil(DatabaseIntegrity.quickCheckFailure(atPath: path))
        let integrity = try await store.registryWriter.read { db in try String.fetchAll(db, sql: "PRAGMA integrity_check") }
        XCTAssertEqual(integrity, ["ok"])
        _ = try await store.insert(Streams(hr: [HRSample(ts: 1_770_000_000, bpm: 61)]), deviceId: "my-whoop")

        let again = StoreCompaction.run(store.registryWriter, policy: testPolicy, diskFreeBytes: plentyOfDisk)
        XCTAssertEqual(again.outcome, .compacted, again.error ?? "")
        XCTAssertEqual(try digest(store.registryWriter)["hrSample"]?.rows, 3_001)
    }

    /// The public entry: the store compacts itself off its actor and reports.
    func testTheStoreCompactsItselfThroughItsOwnEntry() async throws {
        let (store, path) = try await storeWithFreedPages(in: try scratch())
        let before = try digest(store.registryWriter)
        let report = await store.compactIfWorthIt(policy: testPolicy, diskFreeBytes: plentyOfDisk)
        XCTAssertEqual(report.outcome, .compacted, report.error ?? "")
        XCTAssertEqual(try digest(store.registryWriter), before)
        XCTAssertEqual(report.fileBytesAfter, fileBytes(path) + fileBytes(path + "-wal"))
    }

    /// One strap-log line per run on both platforms, with the sizes in megabytes and the reason.
    func testTheReportReadsAsOneLogLine() {
        let done = StoreCompaction.Report(outcome: .compacted, fileBytesBefore: 5_850_000_000,
                                          fileBytesAfter: 3_660_000_000, freeListBytes: 2_190_000_000,
                                          liveBytes: 3_660_000_000, diskFreeBytes: 40_000_000_000,
                                          walTruncated: true, seconds: 169.4, error: nil)
        XCTAssertEqual(done.logLine,
                       "store compaction: compacted, 5850 MB before, 3660 MB after, 169 s, log truncated")
        let busy = StoreCompaction.Report.skipped(.busy, error: "database is locked")
        XCTAssertEqual(busy.logLine, "store compaction: busy (database is locked)")
        let few = StoreCompaction.Report(outcome: .fewFreePages, fileBytesBefore: 3_700_000_000,
                                         fileBytesAfter: 3_700_000_000, freeListBytes: 40_000_000,
                                         liveBytes: 3_660_000_000, diskFreeBytes: nil, walTruncated: false,
                                         seconds: 0.01, error: nil)
        XCTAssertEqual(few.logLine, "store compaction: fewFreePages, 40 MB free of 3700 MB")
    }

    // MARK: - Digest

    /// The digest sees a changed value, a missing row and a changed rowid, and does not depend on row order.
    func testTheDigestNoticesAChangedValueAMissingRowAndAMovedRowid() throws {
        let queue = try DatabaseQueue()
        func make(_ rows: [(Int, String)]) throws -> StoreContentDigest.Table? {
            try queue.write { db in
                try db.execute(sql: "DROP TABLE IF EXISTS t; CREATE TABLE t (k TEXT PRIMARY KEY, v)")
                for (rowid, v) in rows { try db.execute(sql: "INSERT INTO t (rowid, k, v) VALUES (?, ?, ?)", arguments: [rowid, v, v]) }
                return try StoreContentDigest.tables(db, includeRowid: true)["t"]
            }
        }
        let base = try make([(1, "a"), (2, "b")])
        XCTAssertEqual(try make([(2, "b"), (1, "a")]), base, "order does not matter")
        XCTAssertNotEqual(try make([(1, "a"), (2, "c")]), base)
        XCTAssertNotEqual(try make([(1, "a")]), base)
        XCTAssertNotEqual(try make([(1, "a"), (3, "b")]), base)
        let withoutRowid = try queue.read { db in try StoreContentDigest.tables(db, includeRowid: false)["t"] }
        try queue.write { db in try db.execute(sql: "UPDATE t SET rowid = rowid + 10") }
        XCTAssertEqual(try queue.read { db in try StoreContentDigest.tables(db, includeRowid: false)["t"] }, withoutRowid,
                       "without rowids only the columns count")
    }
}
