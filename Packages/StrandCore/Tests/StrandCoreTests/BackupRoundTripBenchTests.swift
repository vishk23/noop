import XCTest
import GRDB
import StrandCore
import WhoopStore

/// Opt-in check of the backup round trip on a COPY of a real store, after the nightly compaction
/// (`CompactSampleLayoutBenchTests.testMeasureCompactionOnACopy` in WhoopStore writes the copy and its digests).
/// Skipped unless `NOOP_BACKUP_BENCH_DB` names that compacted copy and `NOOP_BACKUP_BENCH_SCRATCH` a folder for
/// the archive and the restore. Writes a `.noopbak` through `BackupArchive.writeVerified` (the Apple export), restores
/// it into a fresh path through `BackupArchive.restore`, then compares every table's row count and content hash,
/// rowids included, between the source and the restored store and runs integrity_check and quick_check on it:
///
///     NOOP_BACKUP_BENCH_DB=/path/to/compacted.sqlite NOOP_BACKUP_BENCH_SCRATCH=/path/to/scratch \
///         swift test --filter BackupRoundTripBenchTests
final class BackupRoundTripBenchTests: XCTestCase {
    func testABackupOfACompactedCopyRestoresEveryRow() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let source = env["NOOP_BACKUP_BENCH_DB"], !source.isEmpty,
              let scratchPath = env["NOOP_BACKUP_BENCH_SCRATCH"], !scratchPath.isEmpty else {
            throw XCTSkip("set NOOP_BACKUP_BENCH_DB and NOOP_BACKUP_BENCH_SCRATCH to measure the backup round trip")
        }
        let scratch = URL(fileURLWithPath: scratchPath)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let digestOf: (String) throws -> ([String: StoreContentDigest.Table], [String], [String]) = { path in
            let queue = try DatabaseQueue(path: path)
            defer { try? queue.close() }
            return try queue.read { db in
                (try StoreContentDigest.tables(db, includeRowid: true),
                 try String.fetchAll(db, sql: "PRAGMA integrity_check"),
                 try String.fetchAll(db, sql: "PRAGMA quick_check"))
            }
        }
        let (sourceDigest, _, _) = try digestOf(source)

        let backup = scratch.appendingPathComponent("bench.noopbak")
        let writeStart = Date()
        try BackupArchive.writeVerified(dbURL: URL(fileURLWithPath: source), to: backup, settingsJSON: nil,
                                        manifestJSON: BackupArchive.manifestJSON(appVersion: "bench", appBuild: "0",
                                                                                 platform: "apple"),
                                        scratchRoot: scratch)
        let writeSeconds = Date().timeIntervalSince(writeStart)
        XCTAssertEqual(BackupArchive.verifyContents(at: backup), .verified)
        let archiveBytes = (try FileManager.default.attributesOfItem(atPath: backup.path)[.size] as? NSNumber)?.int64Value
        let entryBytes = BackupArchive.databaseBytes(inBackupAt: backup)

        let target = scratch.appendingPathComponent("restored.sqlite")
        let restoreStart = Date()
        var oversize = false
        var outcome = BackupArchive.restore(from: backup, toDatabaseAt: target.path, scratchRoot: scratch,
                                            applySettings: { _ in })
        if case .tooLarge = outcome {
            // The app asks the wearer here and retries with the limit lifted; the bench answers yes.
            oversize = true
            outcome = BackupArchive.restore(from: backup, toDatabaseAt: target.path, scratchRoot: scratch,
                                            allowOversize: true, applySettings: { _ in })
        }
        let restoreSeconds = Date().timeIntervalSince(restoreStart)
        guard case .imported = outcome else { return XCTFail("restore failed: \(outcome)") }
        try? FileManager.default.removeItem(at: backup)

        let (restoredDigest, integrity, quick) = try digestOf(target.path)
        XCTAssertEqual(integrity, ["ok"])
        XCTAssertEqual(quick, ["ok"])
        XCTAssertEqual(restoredDigest, sourceDigest, "every table, row and rowid of the source is in the restore")
        let differing = sourceDigest.keys.filter { restoredDigest[$0] != sourceDigest[$0] }.sorted()
        print("backup-bench archive=\(archiveBytes ?? -1) entry=\(entryBytes ?? -1) "
              + "write=\(String(format: "%.1f", writeSeconds))s restore=\(String(format: "%.1f", restoreSeconds))s "
              + "oversizeAsked=\(oversize) tables=\(sourceDigest.count) differing=\(differing) "
              + "integrity=\(integrity) quick=\(quick)")
    }
}
