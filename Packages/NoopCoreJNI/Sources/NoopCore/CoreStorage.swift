import Foundation
import WhoopStore

/// Settings › Data & Backup › Storage for Android: the same "where is the on-device space going" the iPhone's
/// `StorageView` shows for the health database, and the clean-up that folds the write-ahead log back into the
/// database file so the freed pages return to the phone.
///
/// Only the database is the core's to measure. The scratch copies an import leaves behind are files in the
/// platform's own cache folder, which the host reads and removes itself (file-system presentation).
enum CoreStorage {
    struct Report: Encodable, Equatable {
        /// The database with its `-wal` and `-shm` files, in bytes; absent for a store with no file.
        let db: Int64?
    }

    static func report(store: WhoopStore) async -> Report {
        Report(db: await store.databaseFileSizeBytes())
    }

    struct CleanUp: Encodable, Equatable {
        let db: Int64?
        /// False when SQLite could not checkpoint; the sizes are then the ones before.
        let checkpointed: Bool
    }

    /// Truncates the write-ahead log. Never touches a row.
    static func cleanUp(store: WhoopStore) async -> CleanUp {
        let done = (try? await store.checkpointWAL()) != nil
        return CleanUp(db: await store.databaseFileSizeBytes(), checkpointed: done)
    }

    static func run(_ op: String, _ args: [String: Any]) async -> String? {
        switch op {
        case "storage.report":
            guard let (store, _) = ShadowSession.storeAndPath else { return #"{"error":"noStore"}"# }
            return CoreRead.json(await report(store: store))
        case "storage.cleanUp":
            guard let (store, _) = ShadowSession.storeAndPath else { return #"{"error":"noStore"}"# }
            return CoreRead.json(await cleanUp(store: store))
        case "storage.compact":
            // The nightly compaction, started by Android's `StoreCompactionWorker` while the phone charges and idles.
            guard let (store, path) = ShadowSession.storeAndPath else { return #"{"error":"noStore"}"# }
            let syncRunning = await ShadowSession.holdsAnalysis
            return CoreRead.json(await compact(store: store, path: path, syncRunning: syncRunning))
        case "storage.migration":
            // How far the store's migrations have come in this process, for the screen over the app while a long
            // one runs. Needs no open store: it is read while the store is still opening.
            return CoreRead.json(migration(StoreMigrationStatus.current, now: Date()))
        case "storage.compactStop":
            // The worker lost its constraints (unplugged, woken) or its time: the VACUUM rolls back.
            ShadowSession.storeAndPath?.store.interruptCompaction()
            return #"{"ok":true}"#
        case "storage.table":
            // One table of the footprint, so the screen can show how far it is; `count` says how many there are.
            guard let (store, _) = ShadowSession.storeAndPath else { return #"{"error":"noStore"}"# }
            let index = (args["index"] as? NSNumber)?.intValue ?? -1
            return CoreRead.json(await table(store: store, index: index))
        default:
            return nil
        }
    }

    /// Compacts the store when it is worth it (`StoreCompaction`), unless a strap is handing history over: its
    /// writes go through this same pool and would wait minutes behind the VACUUM. The VACUUM's temporary copy goes
    /// beside the store, because the SQLite this library links knows no temporary folder an Android app may write.
    static func compact(store: WhoopStore, path: String, syncRunning: Bool,
                        policy: StoreCompaction.Policy = .standard) async -> StoreCompaction.Report {
        if syncRunning { return .skipped(.syncRunning) }
        return await store.compactIfWorthIt(policy: policy,
                                            temporaryDirectory: (path as NSString).deletingLastPathComponent)
    }

    struct Migration: Encodable, Equatable {
        /// A run long enough to show is under way.
        let showing: Bool
        let percent: Int
        let fraction: Double
        /// The first open of this process has finished: the screen may stop asking.
        let settled: Bool
    }

    static func migration(_ p: StoreMigrationProgress, now: Date) -> Migration {
        Migration(showing: p.worthShowing, percent: p.percent(now: now), fraction: p.fraction(now: now),
                  settled: p.settled && !p.migrating)
    }

    struct Table: Encodable, Equatable {
        let count: Int
        let key: String?
        let rows: Int?
        let bytes: Int?
    }

    static func table(store: WhoopStore, index: Int) async -> Table {
        let line = await store.tableFootprint(at: index)
        return Table(count: WhoopStore.footprintTableCount, key: line?.key, rows: line?.rows, bytes: line?.bytes)
    }
}
