import Foundation
import GRDB

/// Gives the store's free pages back to the volume with a VACUUM, when that is worth it and safe.
///
/// SQLite keeps the pages deleted rows leave behind inside the file and reuses them for later rows; only a
/// VACUUM shrinks the file. The WITHOUT ROWID migrations (v100 to v111) free a great deal at once: on a
/// copy of the wearer's 5.3 GB store the file grew to 5.85 GB while it was migrated, and a VACUUM took it
/// to about 3.66 GB. Nothing else in the app ever shrinks the file, so this runs at night while the phone
/// charges (iOS `BGProcessingTask` with external power, Android WorkManager while charging and idle).
///
/// Rules, each one tested in `StoreCompactionTests`:
/// - **Worth it** (`Policy`): the free pages are at least 15 % of the file AND at least 200 MiB. A VACUUM
///   rewrites every live page, and writes it twice (see the next rule), so at the 15 % floor it writes about
///   eleven bytes for every byte it gives back; below that the flash wear and the minutes of a held write
///   lock buy little. The absolute floor keeps a small store from being rewritten for a few megabytes that
///   a week of strap data fills again anyway. After the WITHOUT ROWID migrations the wearer's store has
///   about 37 % (2.2 GB) free; once compacted it stays far under both floors until a large delete.
/// - **Room on the volume**: twice the live data plus a reserve (the same 256 MiB the WITHOUT ROWID
///   migrations keep, `CompactSampleLayout.bytesNeeded`). The VACUUM first builds the compacted database as
///   a temporary file, then writes every page of it into the write-ahead log, and only the checkpoint
///   afterwards shrinks the main file. A volume that does not say how much is free is treated as full.
/// - **Temporary copy on disk**: the store's connections run with `temp_store = MEMORY`, under which that
///   temporary database lives in memory, the whole store of it (measured: 909 MB resident for an 821 MB
///   result, against 182 MB with the copy on disk). The VACUUM switches its connection to FILE and back.
///   On Android the linked SQLite knows no temporary folder an app may write, so the caller names one.
/// - **No other writer**: it runs inside the pool's writer (`writeWithoutTransaction`), so the same pool's
///   writes wait for it; another connection holding the write lock makes it give up after the busy timeout
///   (`.busy`). While it runs, such a connection's writes wait for it the same way and fail after their
///   own busy timeout, which is why the platforms start it only at night and not during a strap sync.
/// - **Never a changed row**: a VACUUM is one transaction, so an interrupted or failed one leaves the file
///   as it was. SQLite renumbers the rowids of a table with neither an INTEGER PRIMARY KEY nor an index
///   (every other table keeps them); a store that holds such a table with gaps in its rowids is not
///   compacted (`.rowidsAtRisk`). Today's schema has none.
///
/// Storage only: no stored or derived value changes. Analysis migration required: no.
public enum StoreCompaction {

    public struct Policy: Sendable, Equatable {
        /// The free pages must be at least this share of the file ...
        public var minimumFreeFraction: Double
        /// ... and at least this many bytes.
        public var minimumFreeBytes: Int64
        /// Free space kept on the volume beyond what the VACUUM itself needs.
        public var reserveBytes: Int64

        public init(minimumFreeFraction: Double, minimumFreeBytes: Int64, reserveBytes: Int64) {
            self.minimumFreeFraction = minimumFreeFraction
            self.minimumFreeBytes = minimumFreeBytes
            self.reserveBytes = reserveBytes
        }

        public static let standard = Policy(minimumFreeFraction: 0.15, minimumFreeBytes: 200 * 1_048_576,
                                            reserveBytes: 256 * 1_048_576)

        public func isWorthIt(freeListBytes: Int64, fileBytes: Int64) -> Bool {
            freeListBytes >= minimumFreeBytes && Double(freeListBytes) >= minimumFreeFraction * Double(fileBytes)
        }

        /// Free bytes the volume must have before the VACUUM starts.
        public func bytesNeeded(liveBytes: Int64) -> Int64 { 2 * liveBytes + reserveBytes }
    }

    public enum Outcome: String, Codable, Sendable {
        /// The VACUUM ran and committed.
        case compacted
        /// Too few free pages to be worth a rewrite (`Policy.isWorthIt`).
        case fewFreePages
        /// The volume lacks the room the VACUUM needs, or does not say.
        case noDiskRoom
        /// Another connection held the write lock past the busy timeout.
        case busy
        /// Interrupted part way (`WhoopStore.interruptCompaction`); rolled back.
        case interrupted
        /// SQLite refused or failed it (a full disk, an I/O error); rolled back. `error` says what.
        case failed
        /// An in-memory store has no file to shrink.
        case noFile
        /// A table a VACUUM would renumber; `error` names it.
        case rowidsAtRisk
        /// The platform found a strap sync running and did not start (`Report.skipped`; never set by `run`).
        case syncRunning
    }

    public struct Report: Codable, Sendable, Equatable {
        public var outcome: Outcome
        /// The main file and its write-ahead log, before and after.
        public var fileBytesBefore: Int64
        public var fileBytesAfter: Int64
        /// Free pages and pages in use, in bytes, as found before.
        public var freeListBytes: Int64
        public var liveBytes: Int64
        /// Free space on the volume, when it was asked (nil when the run stopped before that or it is unknown).
        public var diskFreeBytes: Int64?
        /// Whether the write-ahead log was checkpointed and truncated afterwards.
        public var walTruncated: Bool
        public var seconds: Double
        public var error: String?

        public init(outcome: Outcome, fileBytesBefore: Int64, fileBytesAfter: Int64, freeListBytes: Int64,
                    liveBytes: Int64, diskFreeBytes: Int64?, walTruncated: Bool, seconds: Double, error: String?) {
            self.outcome = outcome
            self.fileBytesBefore = fileBytesBefore
            self.fileBytesAfter = fileBytesAfter
            self.freeListBytes = freeListBytes
            self.liveBytes = liveBytes
            self.diskFreeBytes = diskFreeBytes
            self.walTruncated = walTruncated
            self.seconds = seconds
            self.error = error
        }

        /// The run as one strap-log line, the same on both platforms.
        public var logLine: String {
            func mb(_ bytes: Int64) -> String { "\(bytes / 1_000_000) MB" }
            var line = "store compaction: \(outcome.rawValue)"
            switch outcome {
            case .compacted:
                line += ", \(mb(fileBytesBefore)) before, \(mb(fileBytesAfter)) after, \(Int(seconds.rounded())) s"
                line += walTruncated ? ", log truncated" : ", log not truncated yet"
            case .fewFreePages:
                line += ", \(mb(freeListBytes)) free of \(mb(fileBytesBefore))"
            case .noDiskRoom:
                line += ", needs \(mb(2 * liveBytes)) plus reserve, volume has "
                    + (diskFreeBytes.map(mb) ?? "an unknown amount")
            default:
                break
            }
            if let error { line += " (\(error))" }
            return line
        }

        /// A run that did not start, for a reason found before the store was looked at.
        public static func skipped(_ outcome: Outcome, error: String? = nil) -> Report {
            Report(outcome: outcome, fileBytesBefore: 0, fileBytesAfter: 0, freeListBytes: 0, liveBytes: 0,
                   diskFreeBytes: nil, walTruncated: false, seconds: 0, error: error)
        }
    }

    /// Runs one compaction through `writer` (the store's pool). Never throws: every way it can end is an
    /// `Outcome`. `diskFreeBytes` reads the free space of the store's volume (injected by tests);
    /// `temporaryDirectory` is where SQLite puts the VACUUM's temporary copy (nil: SQLite's own choice,
    /// the app's temporary folder on Apple platforms). `willVacuum` runs on the connection just before
    /// the VACUUM (tests use it to interrupt the statement).
    public static func run(_ writer: some DatabaseWriter, policy: Policy = .standard,
                           diskFreeBytes: ((Database) -> Int64?)? = nil,
                           temporaryDirectory: String? = nil,
                           willVacuum: ((Database) throws -> Void)? = nil) -> Report {
        writer.writeWithoutTransaction { db in
            compact(db, policy: policy, diskFreeBytes: diskFreeBytes,
                    temporaryDirectory: temporaryDirectory, willVacuum: willVacuum)
        }
    }

    /// The work, on the writer's connection, outside any transaction (VACUUM and the checkpoint need that).
    static func compact(_ db: Database, policy: Policy, diskFreeBytes: ((Database) -> Int64?)?,
                        temporaryDirectory: String?, willVacuum: ((Database) throws -> Void)?) -> Report {
        let start = Date()
        var report = Report(outcome: .noFile, fileBytesBefore: 0, fileBytesAfter: 0, freeListBytes: 0,
                            liveBytes: 0, diskFreeBytes: nil, walTruncated: false, seconds: 0, error: nil)
        func finish(_ outcome: Outcome, _ error: String? = nil, path: String? = nil) -> Report {
            report.outcome = outcome
            report.error = error
            if let path { report.fileBytesAfter = fileBytes(path) }
            report.seconds = Date().timeIntervalSince(start)
            return report
        }
        do {
            guard let path = try String.fetchOne(db, sql: "SELECT file FROM pragma_database_list WHERE name = 'main'"),
                  !path.isEmpty else { return finish(.noFile) }
            report.fileBytesBefore = fileBytes(path)
            report.fileBytesAfter = report.fileBytesBefore
            let pageSize = try Int64.fetchOne(db, sql: "PRAGMA page_size") ?? 0
            let pages = try Int64.fetchOne(db, sql: "PRAGMA page_count") ?? 0
            let free = try Int64.fetchOne(db, sql: "PRAGMA freelist_count") ?? 0
            report.freeListBytes = free * pageSize
            report.liveBytes = (pages - free) * pageSize
            guard policy.isWorthIt(freeListBytes: report.freeListBytes, fileBytes: pages * pageSize) else {
                return finish(.fewFreePages)
            }
            let atRisk = try tablesAVacuumWouldRenumber(db)
            guard atRisk.isEmpty else { return finish(.rowidsAtRisk, atRisk.joined(separator: ", ")) }
            report.diskFreeBytes = (diskFreeBytes ?? CompactSampleLayout.freeBytes)(db)
            guard let disk = report.diskFreeBytes, disk >= policy.bytesNeeded(liveBytes: report.liveBytes) else {
                return finish(.noDiskRoom)
            }

            let previousTempStore = try Int.fetchOne(db, sql: "PRAGMA temp_store") ?? 0
            try db.execute(sql: "PRAGMA temp_store = FILE")
            defer { try? db.execute(sql: "PRAGMA temp_store = \(previousTempStore)") }
            if let temporaryDirectory,
               try String.fetchOne(db, sql: "PRAGMA temp_store_directory") != temporaryDirectory {
                let quoted = temporaryDirectory.replacingOccurrences(of: "'", with: "''")
                try db.execute(sql: "PRAGMA temp_store_directory = '\(quoted)'")
            }
            try willVacuum?(db)
            try db.execute(sql: "VACUUM")
            // The VACUUM's pages sit in the write-ahead log, about the size of the live data, and the main
            // file keeps its old length until a checkpoint copies them back. Truncate now, as the open does
            // after a migration; a reader holding a snapshot can refuse it, and the next checkpoint does it.
            report.walTruncated = (try? db.checkpoint(.truncate)) != nil
            return finish(.compacted, path: path)
        } catch {
            let path = try? String.fetchOne(db, sql: "SELECT file FROM pragma_database_list WHERE name = 'main'")
            return finish(outcome(for: error), String(describing: error), path: path.flatMap { $0.isEmpty ? nil : $0 })
        }
    }

    static func outcome(for error: Error) -> Outcome {
        guard let error = error as? DatabaseError else { return .failed }
        switch error.resultCode {
        case .SQLITE_BUSY, .SQLITE_LOCKED: return .busy
        case .SQLITE_INTERRUPT: return .interrupted
        default: return .failed
        }
    }

    /// Rowid tables with neither an INTEGER PRIMARY KEY nor any index whose rowids are not exactly 1 to n.
    /// SQLite's VACUUM copies such a table with fresh rowids (its transfer keeps the rowid only for a table
    /// with an index or an INTEGER PRIMARY KEY); rowids 1 to n come out as they went in.
    static func tablesAVacuumWouldRenumber(_ db: Database) throws -> [String] {
        let tables = try Row.fetchAll(db, sql: """
            SELECT name, sql FROM sqlite_master
            WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND sql NOT LIKE 'CREATE VIRTUAL%'
            ORDER BY name
            """)
        var atRisk: [String] = []
        for table in tables {
            let name: String = table["name"]
            if try CompactSampleLayout.isWithoutRowid(db, table: name) { continue }
            let indexed = try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type = 'index' AND tbl_name = ?)",
                                            arguments: [name]) ?? false
            if indexed { continue }
            let key = try Row.fetchAll(db, sql: "SELECT type FROM pragma_table_info(?) WHERE pk > 0", arguments: [name])
            if key.count == 1, (key[0]["type"] as String).uppercased() == "INTEGER" { continue }
            let quoted = "\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\""
            let row = try Row.fetchOne(db, sql: "SELECT COUNT(*) AS n, COALESCE(MAX(rowid), 0) AS top FROM \(quoted)")
            if (row?["n"] as Int64?) != (row?["top"] as Int64?) { atRisk.append(name) }
        }
        return atRisk
    }

    static func fileBytes(_ path: String) -> Int64 {
        ["", "-wal"].reduce(Int64(0)) { total, suffix in
            total + (((try? FileManager.default.attributesOfItem(atPath: path + suffix)[.size]) as? NSNumber)?.int64Value ?? 0)
        }
    }
}

extension WhoopStore {
    /// Compacts the store when it is worth it and safe (`StoreCompaction`). Off the actor: the VACUUM holds
    /// the pool's writer for minutes on a large store, and the store's reads go on beside it meanwhile.
    public nonisolated func compactIfWorthIt(policy: StoreCompaction.Policy = .standard,
                                             diskFreeBytes: (@Sendable (Database) -> Int64?)? = nil,
                                             temporaryDirectory: String? = nil) async -> StoreCompaction.Report {
        let writer = dbWriter
        do {
            return try await writer.writeWithoutTransaction { db in
                StoreCompaction.compact(db, policy: policy, diskFreeBytes: diskFreeBytes,
                                        temporaryDirectory: temporaryDirectory, willVacuum: nil)
            }
        } catch {
            return .skipped(StoreCompaction.outcome(for: error), error: String(describing: error))
        }
    }

    /// Interrupts a running compaction (and any other statement the store runs at that moment), for a
    /// background task that is about to lose its time. The VACUUM rolls back; the store stays as it was.
    public nonisolated func interruptCompaction() {
        dbWriter.interrupt()
    }
}
