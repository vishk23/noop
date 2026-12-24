import Foundation
import GRDB

extension WhoopStore {
    /// Copies one committed SQLite snapshot, including WAL data, into a fresh standalone file, compacted
    /// (`LiveDatabaseCopy`, `VACUUM INTO` on a reader connection, so free pages stay behind and writers are
    /// not held up). Goal settings are read from that exact copy so the archive's database and settings
    /// cannot disagree. The caller owns the destination and must keep it outside the live store's paths.
    /// Runs outside the store actor: copying a large history must not hold the collector's normal
    /// store executor. The reader's transaction remains isolated from concurrent committed writes.
    public nonisolated func writeBackupSnapshot(to path: String) async throws -> Data? {
        try LiveDatabaseCopy.copy(from: dbWriter, toPath: path)
        let destination = try DatabaseQueue(path: path)
        let goals = try await destination.read { db in
            try Data.fetchOne(db, sql: "SELECT payload FROM goalPreferenceState WHERE id = 1")
        }
        try destination.close()
        return goals
    }
}
