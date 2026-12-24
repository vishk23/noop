import Foundation
import GRDB

/// A per-table row count and content hash of a database, for proving that a maintenance step (a VACUUM, a
/// table rebuild, a backup and restore) kept every row: same count, same hash, table by table.
///
/// The hash is independent of row order (a sum of mixed per-row hashes), so a table rebuilt in another
/// order or another layout compares equal when it holds the same rows. Each row hashes every column with
/// its storage class (an integer 1 and a real 1.0 differ) and, with `includeRowid`, the rowid of a rowid
/// table, which a VACUUM must keep as well. Reads every row: verification work for tests and the opt-in
/// measurement on a store copy, not something the app runs.
public enum StoreContentDigest {
    public struct Table: Codable, Equatable, Sendable, CustomStringConvertible {
        public var rows: Int
        public var hash: UInt64
        public var description: String { "\(rows) rows, \(String(hash, radix: 16))" }
    }

    /// Every table except SQLite's own (`sqlite_*`) and virtual tables (their shadow tables are listed).
    public static func tables(_ db: Database, includeRowid: Bool) throws -> [String: Table] {
        let names = try String.fetchAll(db, sql: """
            SELECT name FROM sqlite_master
            WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND sql NOT LIKE 'CREATE VIRTUAL%'
            """)
        var out: [String: Table] = [:]
        for name in names {
            let quoted = "\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\""
            let rowid = try includeRowid && !CompactSampleLayout.isWithoutRowid(db, table: name)
            let cursor = try Row.fetchCursor(db, sql: "SELECT \(rowid ? "_rowid_, " : "")* FROM \(quoted)")
            var rows = 0
            var sum: UInt64 = 0
            while let row = try cursor.next() {
                var h: UInt64 = 0xcbf2_9ce4_8422_2325
                for index in 0..<row.count {
                    hashValue(row[index] as DatabaseValue, into: &h)
                }
                sum &+= mix(h)
                rows += 1
            }
            out[name] = Table(rows: rows, hash: sum)
        }
        return out
    }

    @inline(__always)
    static func fnv(_ byte: UInt8, _ h: inout UInt64) {
        h = (h ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
    }

    @inline(__always)
    static func fnv64(_ value: UInt64, _ h: inout UInt64) {
        var v = value
        for _ in 0..<8 { fnv(UInt8(truncatingIfNeeded: v), &h); v >>= 8 }
    }

    static func hashValue(_ value: DatabaseValue, into h: inout UInt64) {
        switch value.storage {
        case .null:
            fnv(0, &h)
        case .int64(let v):
            fnv(1, &h); fnv64(UInt64(bitPattern: v), &h)
        case .double(let v):
            fnv(2, &h); fnv64(v.bitPattern, &h)
        case .string(let s):
            fnv(3, &h)
            var n: UInt64 = 0
            for byte in s.utf8 { fnv(byte, &h); n += 1 }
            fnv64(n, &h)
        case .blob(let data):
            fnv(4, &h)
            for byte in data { fnv(byte, &h) }
            fnv64(UInt64(data.count), &h)
        }
    }

    /// splitmix64's finaliser, so the order-free sum of row hashes does not let two changes cancel out linearly.
    @inline(__always)
    static func mix(_ x: UInt64) -> UInt64 {
        var z = x &+ 0x9e37_79b9_7f4a_7c15
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}
