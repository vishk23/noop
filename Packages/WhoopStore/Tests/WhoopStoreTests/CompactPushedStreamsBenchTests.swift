import XCTest
import GRDB
@testable import WhoopStore

/// Opt-in measurement of v106 to v113 on a COPY of a real store, never on a live one. Skipped unless
/// `NOOP_COMPACT_BENCH2_DB` names a database file; the file is migrated and vacuumed in place, so point it
/// at a throwaway copy. Brings the copy to v103 (today's layout) and vacuums it for the baseline, then
/// runs v106 to v113 and vacuums again, printing sizes, the migration time, the peak extra disk the
/// migration took (file plus WAL above the baseline, sampled every 20 ms) and the median time of two
/// typical range reads (a 9-hour R-R window, a 24-hour heart-rate window) in each layout:
///
///     NOOP_COMPACT_BENCH2_DB=/path/to/copy.sqlite swift test --filter CompactPushedStreamsBenchTests
final class CompactPushedStreamsBenchTests: XCTestCase {
    func testMeasurePushedStreamConversionOnACopy() throws {
        guard let path = ProcessInfo.processInfo.environment["NOOP_COMPACT_BENCH2_DB"], !path.isEmpty else {
            throw XCTSkip("set NOOP_COMPACT_BENCH2_DB to a throwaway copy of a store to measure the conversion")
        }
        func bytes() -> Int {
            ["", "-wal"].reduce(0) { total, suffix in
                total + ((try? FileManager.default.attributesOfItem(atPath: path + suffix)[.size] as? Int) ?? 0)
            }
        }
        let queue = try DatabaseQueue(path: path)
        try UpstreamMigrationBridge.adopt(queue)
        try WhoopStore.makeMigrator().migrate(queue, upTo: "v103-compact-stepSample")
        func compact() throws {
            try queue.writeWithoutTransaction { db in try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
            try queue.vacuum()
            try queue.writeWithoutTransaction { db in try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
        }
        try compact()
        let baseline = bytes()

        let tables = CompactSampleLayout.tables.filter { CompactSampleLayout.pushedTables.contains($0) }
        let (device, maxTs) = try queue.read { db -> (String, Int64) in
            let row = try Row.fetchOne(db, sql: "SELECT deviceId, MAX(ts) AS ts FROM hrSample GROUP BY deviceId ORDER BY COUNT(*) DESC LIMIT 1")!
            return (row["deviceId"], row["ts"])
        }
        let night = (maxTs - 2 * 86_400, maxTs - 2 * 86_400 + 9 * 3_600)
        let day = (maxTs - 3 * 86_400, maxTs - 2 * 86_400)
        func median(_ body: () throws -> Int) throws -> (ms: Double, rows: Int) {
            var times: [Double] = []
            var rows = 0
            for _ in 0..<9 {
                let start = Date()
                rows = try body()
                times.append(Date().timeIntervalSince(start) * 1000)
            }
            return (times.sorted()[times.count / 2], rows)
        }
        func reads() throws -> String {
            let rr = try median {
                try queue.read { db in
                    try Row.fetchAll(db, sql: "SELECT ts, rrMs, seq, ord, srcChannel, tsSuspect FROM rrInterval WHERE deviceId = ? AND ts >= ? AND ts < ? ORDER BY ts",
                                     arguments: [device, night.0, night.1]).count
                }
            }
            let hr = try median {
                try queue.read { db in
                    try Row.fetchAll(db, sql: "SELECT ts, bpm FROM hrSample WHERE deviceId = ? AND ts >= ? AND ts < ? ORDER BY ts",
                                     arguments: [device, day.0, day.1]).count
                }
            }
            return String(format: "rrNight=%.2fms(%d rows) hrDay=%.2fms(%d rows)", rr.ms, rr.rows, hr.ms, hr.rows)
        }
        func tableBytes() -> String {
            (try? queue.read { db in
                try Row.fetchAll(db, sql: "SELECT name, SUM(pgsize) AS bytes FROM dbstat WHERE aggregate = TRUE GROUP BY name ORDER BY bytes DESC LIMIT 16")
                    .map { "\($0["name"] as String)=\(($0["bytes"] as Int) / 1024)K" }.joined(separator: " ")
            }) ?? "dbstat unavailable"
        }
        let counts: [String: Int] = try queue.read { db in
            var out: [String: Int] = [:]
            for table in tables { out[table] = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") }
            return out
        }
        let readsBefore = try reads()
        let layoutBefore = tableBytes()

        // One migration at a time, so the peak extra disk is known per table (the room rule needs it).
        var peaks: [String] = []
        var overallPeak = baseline
        let start = Date()
        for table in tables {
            let floor = bytes()
            var peak = floor
            let lock = NSLock()
            var samplingOn = true
            let sampling = DispatchQueue(label: "bench.sampling")
            sampling.async {
                while lock.withLock({ samplingOn }) {
                    let now = bytes()
                    lock.withLock { peak = max(peak, now) }
                    usleep(20_000)
                }
            }
            let identifier = WhoopStore.makeMigrator().migrations.first { $0.hasSuffix("-compact-\(table)") && $0 >= "v104" }!
            try WhoopStore.makeMigrator().migrate(queue, upTo: identifier)
            lock.withLock { samplingOn = false }
            sampling.sync {}
            let extra = lock.withLock { peak } - floor
            overallPeak = max(overallPeak, lock.withLock { peak })
            peaks.append("\(table)=\(extra / 1024)K(\(counts[table] ?? 0) rows, \((counts[table] ?? 0) > 0 ? extra / (counts[table] ?? 1) : 0) B/row)")
        }
        try WhoopStore.makeMigrator().migrate(queue)
        let migrateSeconds = Date().timeIntervalSince(start)
        let peak = overallPeak
        print("compact2-bench peak extra per table: \(peaks.joined(separator: " "))")
        let afterMigration = bytes()

        try queue.read { db in
            for table in tables {
                XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)"), counts[table], table)
                XCTAssertTrue(try CompactSampleLayout.isWithoutRowid(db, table: table), table)
            }
            XCTAssertEqual(try String.fetchOne(db, sql: "PRAGMA quick_check"), "ok")
        }
        let readsAfterUnvacuumed = try reads()
        let vacuumStart = Date()
        try compact()
        let vacuumSeconds = Date().timeIntervalSince(vacuumStart)
        let afterVacuum = bytes()
        let readsAfter = try reads()
        let buckets = try queue.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM rawStreamBucket") ?? 0 }
        print("compact2-bench rows=\(counts) buckets=\(buckets)")
        print("compact2-bench bytes baseline(v103,vacuumed)=\(baseline) afterMigration=\(afterMigration) "
              + "peakExtra=\(peak - baseline) migrate=\(String(format: "%.2f", migrateSeconds))s "
              + "vacuum=\(String(format: "%.2f", vacuumSeconds))s afterVacuum=\(afterVacuum)")
        print("compact2-bench reads before: \(readsBefore)")
        print("compact2-bench reads after (unvacuumed): \(readsAfterUnvacuumed)")
        print("compact2-bench reads after (vacuumed): \(readsAfter)")
        print("compact2-bench layout before: \(layoutBefore)")
        print("compact2-bench layout after: \(tableBytes())")
    }
}
