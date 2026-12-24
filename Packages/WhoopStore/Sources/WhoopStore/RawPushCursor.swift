import Foundation
import GRDB

/// The self-hosted push's append cursor for the raw streams (#1314, `docs/PUSH_PROTOCOL.md`), without a
/// rowid.
///
/// The push used to page `hrSample`, `rrInterval`, `event`, `battery`, `spo2Sample`, `skinTempSample`,
/// `respSample` and `gravitySample` by `rowid > cursor ORDER BY rowid`: the rowid was the insert position,
/// so a late offload of an OLD timestamp (which a strap does after every gap) still came after the cursor.
/// A cursor on the natural key alone would strand exactly those rows. Since v106 to v113 these tables
/// have no rowid (`CompactSampleLayout`), so the insert position lives in `rawStreamBucket`: per stream,
/// device and 4096-second bucket, the counter value of the latest row that landed there.
///
/// The cursor is a SWEEP over the buckets changed since the last completed sweep:
/// - `doneSeq`: every row in a bucket whose `seq <= doneSeq` has been delivered.
/// - `targetSeq`: the counter when this sweep started. Completing the sweep sets `doneSeq` to it, never to
///   the counter at the end, so a row landing in a bucket the sweep already passed (its `seq` is above
///   `targetSeq`) is picked up by the next sweep instead of being declared done.
/// - `lastKey`: the natural key of the last delivered row of this sweep; the sweep walks the changed
///   buckets in key order and resumes after it.
/// Cost: a changed bucket is sent again whole (receivers upsert by key, so this is idempotent); a live
/// stream re-sends at most the one bucket it was still filling, a backfill only the buckets it touched.
///
/// A cursor saved by the rowid version (it had delivered every row up to rowid R) carries over as
/// `doneSeq = R`: the counter continues the rowid numbering and each bucket was seeded with the highest
/// rowid in it, so every undelivered row (rowid above R) sits in a bucket with `seq > R`, and a bucket
/// holding only delivered rows is not sent again.
///
/// The same query serves both layouts (a phone without room to convert keeps rowid tables with the bucket
/// log already kept), so the pages are identical before and after the conversion. Android's `PushDao`
/// issues the statement `pageSQL` builds; keep the two in step.
public enum RawPushCursor {
    /// One pushed stream: its natural key without `deviceId` (starting with `ts`) and its exported columns,
    /// in the order of the protocol's v1 registry.
    public struct Spec: Sendable, Equatable {
        public let table: String
        public let keyColumns: [String]
        public let dataColumns: [String]
        public var columns: [String] { keyColumns + dataColumns }
    }

    public static let specs: [Spec] = [
        Spec(table: "hrSample", keyColumns: ["ts"], dataColumns: ["bpm"]),
        Spec(table: "rrInterval", keyColumns: ["ts", "rrMs", "seq"], dataColumns: ["ord", "srcChannel", "tsSuspect"]),
        Spec(table: "event", keyColumns: ["ts", "kind"], dataColumns: ["payloadJSON"]),
        Spec(table: "battery", keyColumns: ["ts"], dataColumns: ["soc", "mv", "charging"]),
        Spec(table: "spo2Sample", keyColumns: ["ts"], dataColumns: ["red", "ir"]),
        Spec(table: "skinTempSample", keyColumns: ["ts"], dataColumns: ["raw", "aux1Raw", "aux2Raw"]),
        Spec(table: "respSample", keyColumns: ["ts"], dataColumns: ["raw"]),
        Spec(table: "gravitySample", keyColumns: ["ts"], dataColumns: ["x", "y", "z", "dynAccel"]),
    ]

    public static func spec(for table: String) -> Spec? { specs.first { $0.table == table } }

    public struct Sweep: Equatable, Sendable {
        public var doneSeq: Int64
        public var targetSeq: Int64?
        public var lastKey: [DatabaseValue]?

        public init(doneSeq: Int64, targetSeq: Int64?, lastKey: [DatabaseValue]?) {
            self.doneSeq = doneSeq
            self.targetSeq = targetSeq
            self.lastKey = lastKey
        }

        /// No cursor yet: everything is to be sent.
        public static let start = Sweep(doneSeq: 0, targetSeq: nil, lastKey: nil)

        /// The sweep a rowid cursor that had delivered every row up to `rowid` becomes.
        public static func carryingOver(rowid: Int64) -> Sweep { Sweep(doneSeq: rowid, targetSeq: nil, lastKey: nil) }
    }

    /// One page: the rows in delivery order and the sweep to resume from once all of them are delivered.
    /// Empty rows mean nothing is left; `sweep` then holds the completed sweep, to be saved.
    public struct Page {
        public let rows: [Row]
        public let sweep: Sweep
    }

    /// The insert frontier of `table` (`rawStreamCounter`), which `targetSeq` is taken from.
    public static let frontierSQL = "SELECT COALESCE(MAX(inserted), 0) FROM rawStreamCounter WHERE tableName = ?"

    /// The page statement. Binds, in order: deviceId, doneSeq, first bucket, deviceId, the last key's
    /// values (when `afterKey`), limit. The bucket log is the outer loop in bucket order (CROSS JOIN fixes
    /// the order); each bucket is one range of the stream's own `(deviceId, ts, …)` key, so neither the
    /// matching rows are sorted nor the stream scanned.
    public static func pageSQL(spec: Spec, afterKey: Bool) -> String {
        let shift = CompactSampleLayout.bucketShift
        let selected = spec.columns.map { "s.\"\($0)\"" }.joined(separator: ", ")
        let key = spec.keyColumns.map { "s.\"\($0)\"" }
        var sql = "SELECT \(selected) FROM \(CompactSampleLayout.bucketTable) AS b CROSS JOIN \(spec.table) AS s "
            + "WHERE b.tableName = '\(spec.table)' AND b.deviceId = ? AND b.seq > ? AND b.bucket >= ? "
            + "AND s.deviceId = ? AND s.ts >= (b.bucket << \(shift)) AND s.ts < ((b.bucket + 1) << \(shift))"
        if afterKey {
            let placeholders = spec.keyColumns.map { _ in "?" }.joined(separator: ", ")
            sql += key.count == 1 ? " AND \(key[0]) > ?" : " AND (\(key.joined(separator: ", "))) > (\(placeholders))"
        }
        sql += " ORDER BY b.bucket, \(key.joined(separator: ", ")) LIMIT ?"
        return sql
    }

    public static func pageArguments(spec: Spec, deviceId: String, sweep: Sweep, limit: Int) -> [DatabaseValueConvertible?] {
        let firstBucket: Int64
        if let ts = sweep.lastKey?.first.flatMap({ Int64.fromDatabaseValue($0) }) {
            firstBucket = ts >> Int64(CompactSampleLayout.bucketShift)
        } else {
            firstBucket = Int64.min >> Int64(CompactSampleLayout.bucketShift)
        }
        var arguments: [DatabaseValueConvertible?] = [deviceId, sweep.doneSeq, firstBucket, deviceId]
        if let lastKey = sweep.lastKey { arguments += lastKey.map { $0 as DatabaseValueConvertible? } }
        arguments.append(limit)
        return arguments
    }

    /// Whether a saved sweep still describes this database: the counter has not gone below it (a restored
    /// or replaced store numbers from its own past) and the last delivered row is still there. When not,
    /// the push starts over from `.start`, as the rowid cursor did on a missing or changed row.
    public static func isValid(_ db: Database, spec: Spec, deviceId: String, sweep: Sweep) throws -> Bool {
        let frontier = try Int64.fetchOne(db, sql: frontierSQL, arguments: [spec.table]) ?? 0
        if frontier < max(sweep.doneSeq, sweep.targetSeq ?? 0) { return false }
        guard let lastKey = sweep.lastKey else { return true }
        guard lastKey.count == spec.keyColumns.count else { return false }
        let match = spec.keyColumns.map { "\"\($0)\" = ?" }.joined(separator: " AND ")
        return try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM \(spec.table) WHERE deviceId = ? AND \(match))",
                                 arguments: StatementArguments([deviceId as DatabaseValueConvertible?] + lastKey.map { $0 })) ?? false
    }

    /// The next page of `deviceId`'s rows in `spec.table` from `sweep`. A sweep that finds nothing left
    /// completes (`doneSeq` becomes its `targetSeq`) and, when rows arrived meanwhile, the next one starts
    /// at once, so a page is empty only when nothing at all is waiting.
    public static func page(_ db: Database, spec: Spec, deviceId: String, sweep: Sweep, limit: Int) throws -> Page {
        var sweep = sweep
        for _ in 0..<2 {
            if sweep.targetSeq == nil {
                let frontier = try Int64.fetchOne(db, sql: frontierSQL, arguments: [spec.table]) ?? 0
                guard frontier > sweep.doneSeq else { return Page(rows: [], sweep: sweep) }
                sweep = Sweep(doneSeq: sweep.doneSeq, targetSeq: frontier, lastKey: nil)
            }
            let rows = try Row.fetchAll(db, sql: pageSQL(spec: spec, afterKey: sweep.lastKey != nil),
                                        arguments: StatementArguments(pageArguments(spec: spec, deviceId: deviceId,
                                                                                    sweep: sweep, limit: limit)))
            if let last = rows.last {
                var next = sweep
                next.lastKey = spec.keyColumns.map { last[$0] }
                return Page(rows: rows, sweep: next)
            }
            sweep = Sweep(doneSeq: sweep.targetSeq ?? sweep.doneSeq, targetSeq: nil, lastKey: nil)
        }
        return Page(rows: [], sweep: sweep)
    }
}
