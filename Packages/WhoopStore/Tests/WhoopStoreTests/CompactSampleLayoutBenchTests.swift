import XCTest
import GRDB
@testable import WhoopStore

/// Opt-in measurement of the v100 to v103 conversion on a COPY of a real store, never on a live one.
/// Skipped unless `NOOP_COMPACT_BENCH_DB` names a database file; the file is migrated in place, so point
/// it at a throwaway copy. Prints the open (migration) time, the file size before, after the migration and
/// after a VACUUM, and the row counts, so the numbers in the layout decision can be re-measured on any
/// machine with any copy:
///
///     NOOP_COMPACT_BENCH_DB=/path/to/copy.sqlite swift test --filter CompactSampleLayoutBenchTests
final class CompactSampleLayoutBenchTests: XCTestCase {
    func testMeasureConversionOnACopy() async throws {
        guard let path = ProcessInfo.processInfo.environment["NOOP_COMPACT_BENCH_DB"], !path.isEmpty else {
            throw XCTSkip("set NOOP_COMPACT_BENCH_DB to a throwaway copy of a store to measure the conversion")
        }
        func bytes() -> Int {
            ["", "-wal"].reduce(0) { total, suffix in
                total + ((try? FileManager.default.attributesOfItem(atPath: path + suffix)[.size] as? Int) ?? 0)
            }
        }
        let before = bytes()
        let counts: [String: Int] = try await DatabaseQueue(path: path).read { db in
            var out: [String: Int] = [:]
            for table in CompactSampleLayout.tables { out[table] = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") }
            return out
        }
        let start = Date()
        let store = try await WhoopStore(path: path)
        let openSeconds = Date().timeIntervalSince(start)
        let afterMigration = bytes()
        try await store.registryWriter.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
        }
        let vacuumStart = Date()
        try await store.registryWriter.vacuum()
        let vacuumSeconds = Date().timeIntervalSince(vacuumStart)
        try await store.registryWriter.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
        }
        let afterVacuum = bytes()
        try await store.registryWriter.read { db in
            for (table, count) in counts {
                XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)"), count, table)
                XCTAssertTrue(try CompactSampleLayout.isWithoutRowid(db, table: table), table)
            }
        }
        print("compact-bench rows=\(counts) open+migrate=\(String(format: "%.2f", openSeconds))s "
              + "bytes before=\(before) afterMigration=\(afterMigration) "
              + "vacuum=\(String(format: "%.2f", vacuumSeconds))s afterVacuum=\(afterVacuum)")
    }

    /// Opt-in measurement of the nightly compaction (`StoreCompaction`) on a COPY of a real store, never a
    /// live one. Skipped unless `NOOP_COMPACTION_BENCH_DB` names a throwaway copy; it is migrated and
    /// compacted in place. Records per-table row counts and content hashes on the untouched copy, after the
    /// migrations and after the compaction, runs integrity_check and quick_check, and writes it all as JSON
    /// to `NOOP_COMPACTION_BENCH_OUT` (default: beside the copy) for the backup round trip
    /// (`BackupRoundTripBenchTests` in StrandCore) to compare against:
    ///
    ///     NOOP_COMPACTION_BENCH_DB=/path/to/copy.sqlite swift test --filter CompactSampleLayoutBenchTests
    func testMeasureCompactionOnACopy() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["NOOP_COMPACTION_BENCH_DB"], !path.isEmpty else {
            throw XCTSkip("set NOOP_COMPACTION_BENCH_DB to a throwaway copy of a store to measure the compaction")
        }
        let out = env["NOOP_COMPACTION_BENCH_OUT"] ?? path + ".compaction.json"
        func bytes() -> Int64 { StoreCompaction.fileBytes(path) }
        func clock<T>(_ work: () async throws -> T) async rethrows -> (T, Double) {
            let start = Date()
            let value = try await work()
            return (value, Date().timeIntervalSince(start))
        }

        let fileBefore = bytes()
        let untouched = try DatabaseQueue(path: path)
        let (columnsBefore, hashSeconds) = try await clock {
            try await untouched.read { db in try StoreContentDigest.tables(db, includeRowid: false) }
        }
        try untouched.close()

        let (store, openSeconds) = try await clock { try await WhoopStore(path: path) }
        let afterMigration = bytes()
        let (columnsMigrated, rowidsMigrated) = try await store.registryWriter.read { db in
            (try StoreContentDigest.tables(db, includeRowid: false), try StoreContentDigest.tables(db, includeRowid: true))
        }
        let report = await store.compactIfWorthIt()
        let afterCompaction = bytes()
        let (rowidsCompacted, integrity, quick) = try await store.registryWriter.read { db in
            (try StoreContentDigest.tables(db, includeRowid: true),
             try String.fetchAll(db, sql: "PRAGMA integrity_check"),
             try String.fetchAll(db, sql: "PRAGMA quick_check"))
        }

        XCTAssertEqual(report.outcome, .compacted, report.error ?? "")
        XCTAssertEqual(rowidsCompacted, rowidsMigrated, "the compaction keeps every table, row and rowid")
        XCTAssertEqual(integrity, ["ok"])
        XCTAssertEqual(quick, ["ok"])
        let changed = columnsBefore.keys.filter { columnsMigrated[$0] != columnsBefore[$0] }.sorted()
        let added = columnsMigrated.keys.filter { columnsBefore[$0] == nil }.sorted()

        struct Result: Encodable {
            let fileBefore, afterMigration, afterCompaction: Int64
            let hashSeconds, openSeconds: Double
            let report: StoreCompaction.Report
            let integrity, quick: [String]
            let changedByMigration, addedByMigration: [String]
            let columnsBefore, columnsMigrated, rowidsMigrated, rowidsCompacted: [String: StoreContentDigest.Table]
        }
        let result = Result(fileBefore: fileBefore, afterMigration: afterMigration, afterCompaction: afterCompaction,
                            hashSeconds: hashSeconds, openSeconds: openSeconds, report: report,
                            integrity: integrity, quick: quick, changedByMigration: changed, addedByMigration: added,
                            columnsBefore: columnsBefore, columnsMigrated: columnsMigrated,
                            rowidsMigrated: rowidsMigrated, rowidsCompacted: rowidsCompacted)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(result).write(to: URL(fileURLWithPath: out))
        print("compaction-bench bytes before=\(fileBefore) afterMigration=\(afterMigration) "
              + "afterCompaction=\(afterCompaction) open+migrate=\(String(format: "%.1f", openSeconds))s "
              + "compaction=\(report.outcome.rawValue) \(String(format: "%.1f", report.seconds))s "
              + "changedByMigration=\(changed) addedByMigration=\(added) json=\(out)")
    }
}
