import GRDB
import XCTest
@testable import WhoopStore

/// The snapshot Android's backup is made from (`WhoopStore.writeBackupSnapshot`, read through `CoreBackup`).
/// It is the compacted store: the pages rows were deleted from stay behind, every row travels.
final class BackupSnapshotTests: XCTestCase {

    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("snapshot-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func fileBytes(_ path: String) throws -> Int64 {
        (try FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
    }

    func testTheSnapshotOfAStoreWithDeletedRowsIsSmallerAndHoldsEveryRow() async throws {
        let dir = try scratch()
        let live = dir.appendingPathComponent("whoop.sqlite").path
        let store = try await WhoopStore(path: live)
        let payload = Data(repeating: 0x5A, count: 4_096)
        try await store.registryWriter.write { db in
            try db.execute(sql: "CREATE TABLE padding (id INTEGER PRIMARY KEY, blob BLOB)")
            for _ in 0..<2_000 { try db.execute(sql: "INSERT INTO padding (blob) VALUES (?)", arguments: [payload]) }
        }
        try await store.registryWriter.write { db in try db.execute(sql: "DELETE FROM padding WHERE id % 4 != 0") }
        try await store.checkpointWAL()
        let liveBytes = try fileBytes(live)

        let snapshot = dir.appendingPathComponent("snapshot.sqlite").path
        _ = try await store.writeBackupSnapshot(to: snapshot)

        for suffix in ["-wal", "-shm"] {
            XCTAssertFalse(FileManager.default.fileExists(atPath: snapshot + suffix), "no \(suffix) beside the snapshot")
        }
        let snapshotBytes = try fileBytes(snapshot)
        XCTAssertLessThan(snapshotBytes, liveBytes / 2,
                          "the snapshot is compacted (\(snapshotBytes) bytes), not page for page (\(liveBytes))")
        XCTAssertNil(DatabaseIntegrity.quickCheckFailure(atPath: snapshot))
        let copy = try DatabaseQueue(path: snapshot)
        let (rows, migrations, liveMigrations) = try await (
            copy.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM padding") ?? 0 },
            copy.read { db in try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY 1") },
            store.registryWriter.read { db in
                try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY 1")
            })
        XCTAssertEqual(rows, 500)
        XCTAssertEqual(migrations, liveMigrations, "the snapshot is at the live store's migration")
    }

    /// The snapshot is copied on one of the pool's readers while the store keeps committing. Each commit
    /// writes a pair of rows into two tables, so a snapshot holding one row of a pair without the other
    /// would be a transaction seen half.
    func testASnapshotTakenWhileTheStoreCommitsHoldsWholeTransactions() async throws {
        let dir = try scratch()
        let live = dir.appendingPathComponent("whoop.sqlite").path
        let store = try await WhoopStore(path: live)
        let writer = store.registryWriter
        let payload = Data(repeating: 0x33, count: 2_048)
        try await writer.write { db in
            try db.execute(sql: "CREATE TABLE head (id INTEGER PRIMARY KEY, blob BLOB)")
            try db.execute(sql: "CREATE TABLE tail (id INTEGER PRIMARY KEY, blob BLOB)")
            for _ in 0..<500 {
                try db.execute(sql: "INSERT INTO head (blob) VALUES (?)", arguments: [payload])
                try db.execute(sql: "INSERT INTO tail (blob) VALUES (?)", arguments: [payload])
            }
        }
        let writing = Task.detached {
            for _ in 0..<300 {
                try writer.write { db in
                    try db.execute(sql: "INSERT INTO head (blob) VALUES (?)", arguments: [payload])
                    try db.execute(sql: "INSERT INTO tail (blob) VALUES (?)", arguments: [payload])
                }
            }
        }
        let snapshot = dir.appendingPathComponent("snapshot.sqlite").path
        _ = try await store.writeBackupSnapshot(to: snapshot)
        try await writing.value

        XCTAssertNil(DatabaseIntegrity.quickCheckFailure(atPath: snapshot))
        let copy = try DatabaseQueue(path: snapshot)
        let (heads, tails) = try await copy.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM head") ?? 0,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM tail") ?? 0)
        }
        XCTAssertEqual(heads, tails, "every pair is whole in the snapshot")
        XCTAssertGreaterThanOrEqual(heads, 500)
    }
}
