import Foundation
import GRDB

/// Files what a Health Connect import read: only rows that are new or whose imported values changed
/// (DX23876/noop#72). An import reads its whole window again every time, so counting and rewriting every row it read
/// reported old data as new on each pull and emptied the columns the analysis had filled.
///
/// Only the columns the import owns are compared and written. A value the import did not read leaves the stored one
/// alone: "not read" is not "gone". Nothing here writes to Health Connect.
public enum HealthConnectRows {
    public typealias Row = [String: DatabaseValue]

    struct Table { let key: [String]; let owned: [String] }

    static let tables: [String: Table] = [
        "appleDaily": Table(key: ["deviceId", "day"],
                            owned: ["steps", "activeKcal", "basalKcal", "vo2max", "avgHr", "weightKg"]),
        "appleStepHour": Table(key: ["deviceId", "ts"], owned: ["steps"]),
        "metricSeries": Table(key: ["deviceId", "day", "key"], owned: ["value"]),
        "dailyMetric": Table(key: ["deviceId", "day"],
                             owned: ["totalSleepMin", "restingHr", "avgHrv", "spo2Pct", "respRateBpm", "exerciseCount"]),
        "workout": Table(key: ["deviceId", "startTs", "sport"],
                         owned: ["endTs", "source", "durationS", "energyKcal", "avgHr", "maxHr", "distanceM", "notes",
                                 "routePolyline"]),
    ]

    /// Every table in one transaction; per table the keys of the rows that were new or changed, in the order read.
    public static func store(_ input: [String: [Row]], in writer: any DatabaseWriter) async throws -> [String: [Row]] {
        try await writer.write { db in
            var changed: [String: [Row]] = [:]
            for (name, rows) in input {
                guard let table = tables[name] else { continue }
                var keys: [Row] = []
                for row in merged(rows, table: table) where try store(row, name: name, table: table, db: db) {
                    keys.append(row.filter { table.key.contains($0.key) })
                }
                if !keys.isEmpty { changed[name] = keys }
            }
            // No raw sample moved, so no day is derived again for it (as Apple's import): the next pass only must not
            // be skipped, and a day's own signature (its workouts, its weight) still invalidates it.
            if !changed.isEmpty { try WhoopStore.bumpSensorWriteSeq(db) }
            return changed
        }
    }

    /// Records that describe one session (the same key) become one row: the longer one stands, the others fill what
    /// it left out. The order they were read in does not matter, so repeated imports agree.
    static func merged(_ rows: [Row], table: Table) -> [Row] {
        var order: [Row] = [], groups: [Row: [Row]] = [:]
        for row in rows {
            let key = row.filter { table.key.contains($0.key) }
            guard key.count == table.key.count, key.values.allSatisfy({ !$0.isNull }) else { continue }
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(row)
        }
        return order.map { key in
            let ranked = (groups[key] ?? []).sorted { a, b in
                let (endA, endB) = (number(a["endTs"]) ?? 0, number(b["endTs"]) ?? 0)
                if endA != endB { return endA > endB }
                let (filledA, filledB) = (a.values.filter { !$0.isNull }.count, b.values.filter { !$0.isNull }.count)
                return filledA != filledB ? filledA > filledB : text(a) < text(b)
            }
            return ranked.dropFirst().reduce(ranked[0]) { kept, other in
                kept.merging(other) { mine, theirs in mine.isNull ? theirs : mine }
            }
        }
    }

    private static func store(_ row: Row, name: String, table: Table, db: Database) throws -> Bool {
        let key = table.key.map { row[$0] ?? .null }
        let fresh = table.owned.compactMap { column in row[column].flatMap { $0.isNull ? nil : (column, $0) } }
        guard !fresh.isEmpty else { return false }
        // A session the wearer removed is neither stored nor reported as new on every later pull.
        if name == "workout", let device = row["deviceId"], let start = row["startTs"],
           try WhoopStore.isRemovedImport(deviceId: device, startTs: start, in: db) { return false }
        let matches = table.key.map { "\"\($0)\" = ?" }.joined(separator: " AND ")
        guard let stored = try GRDB.Row.fetchOne(db, sql: "SELECT * FROM \(name) WHERE \(matches)",
                                                 arguments: StatementArguments(key)) else {
            let columns = table.key + fresh.map(\.0)
            try db.execute(sql: """
                INSERT INTO \(name) (\(columns.map { "\"\($0)\"" }.joined(separator: ", ")))
                VALUES (\(columns.map { _ in "?" }.joined(separator: ", ")))
                """, arguments: StatementArguments(key + fresh.map(\.1)))
            return true
        }
        let changes = fresh.filter { !same(stored[$0.0] as DatabaseValue, $0.1) }
        guard !changes.isEmpty else { return false }
        try db.execute(sql: "UPDATE \(name) SET \(changes.map { "\"\($0.0)\" = ?" }.joined(separator: ", ")) WHERE \(matches)",
                       arguments: StatementArguments(changes.map(\.1) + key))
        return true
    }

    /// 3 and 3.0 are one value: a whole number crosses the bridge as an integer and is stored as a real.
    static func same(_ a: DatabaseValue, _ b: DatabaseValue) -> Bool {
        if let x = number(a), let y = number(b) { return abs(x - y) < 1e-9 }
        return a == b
    }

    private static func number(_ value: DatabaseValue?) -> Double? {
        switch value?.storage {
        case .int64(let i)?: return Double(i)
        case .double(let d)?: return d
        default: return nil
        }
    }

    private static func text(_ row: Row) -> String {
        row.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "|")
    }
}
