import Foundation
import GRDB
import StrandTraining

/// The dated entries of every planner (`PlannedDay`, migration v96). `PlannedWeek` reads them beside the active
/// plan; the coach's plan book (`CoachPlanStore`) is a thin adapter over the rows whose source is `.coach`.
extension WhoopStore {

    /// Entries from `from` through `to` (inclusive day keys), every source unless `source` is given, oldest first.
    public func plannedDays(from: String, to: String, source: PlannedDay.Source? = nil) async throws -> [PlannedDay] {
        try syncRead { db in
            var sql = "SELECT * FROM plannedDay WHERE day >= ? AND day <= ?"
            var arguments: [DatabaseValueConvertible] = [from, to]
            if let source {
                sql += " AND source = ?"
                arguments.append(source.rawValue)
            }
            sql += " ORDER BY day, createdAt, id"
            return try Row.fetchAll(db, sql: sql, arguments: StatementArguments(arguments)).compactMap(Self.plannedDay)
        }
    }

    /// Every entry of one source, newest day first.
    public func plannedDays(source: PlannedDay.Source) async throws -> [PlannedDay] {
        try syncRead { db in
            try Row.fetchAll(db, sql: "SELECT * FROM plannedDay WHERE source = ? ORDER BY day DESC, createdAt DESC",
                             arguments: [source.rawValue]).compactMap(Self.plannedDay)
        }
    }

    public func plannedDay(id: String) async throws -> PlannedDay? {
        try syncRead { db in
            try Row.fetchOne(db, sql: "SELECT * FROM plannedDay WHERE id = ?", arguments: [id]).flatMap(Self.plannedDay)
        }
    }

    /// Writes entries, replacing a stored row with the same id.
    public func upsertPlannedDays(_ entries: [PlannedDay]) async throws {
        guard !entries.isEmpty else { return }
        try syncWrite { db in
            for entry in entries { try Self.writePlannedDay(entry, replace: true, in: db) }
        }
    }

    /// Writes only the entries whose id is not stored yet, and returns how many it wrote. The import of the coach's
    /// old JSON file uses it: running it twice, or after a restore brought the file back, changes no row the table
    /// already holds.
    @discardableResult
    public func insertMissingPlannedDays(_ entries: [PlannedDay]) async throws -> Int {
        guard !entries.isEmpty else { return 0 }
        return try syncWrite { db in
            var written = 0
            for entry in entries {
                try Self.writePlannedDay(entry, replace: false, in: db)
                written += db.changesCount
            }
            return written
        }
    }

    public func deletePlannedDays(ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        try syncWrite { db in
            for id in ids { try db.execute(sql: "DELETE FROM plannedDay WHERE id = ?", arguments: [id]) }
        }
    }

    static func writePlannedDay(_ e: PlannedDay, replace: Bool, in db: Database) throws {
        try db.execute(sql: """
            INSERT \(replace ? "OR REPLACE" : "OR IGNORE") INTO plannedDay
              (id, day, source, intent, family, title, routineId, durationMin, zone, status, movedFrom,
               completionEvidence, skipReason, detail, createdAt, updatedAt)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, arguments: [e.id, e.day, e.source.rawValue, e.intent.rawValue, e.family?.rawValue, e.title,
                              e.routineId?.uuidString, e.durationMin, e.zone, e.status.rawValue, e.movedFrom,
                              e.completionEvidence, e.skipReason, e.detail, e.createdAt, e.updatedAt])
    }

    static func plannedDay(_ row: Row) -> PlannedDay? {
        guard let source = PlannedDay.Source(rawValue: row["source"]),
              let status = PlannedDay.Status(rawValue: row["status"]) else { return nil }
        let routine: String? = row["routineId"]
        let family: String? = row["family"]
        return PlannedDay(id: row["id"], day: row["day"], source: source,
                          intent: PlannedDay.Intent(rawValue: row["intent"]) ?? .easy,
                          family: family.flatMap(PlannedDay.Family.init(rawValue:)), title: row["title"],
                          routineId: routine.flatMap(UUID.init(uuidString:)), durationMin: row["durationMin"],
                          zone: row["zone"], status: status, movedFrom: row["movedFrom"],
                          completionEvidence: row["completionEvidence"], skipReason: row["skipReason"],
                          detail: row["detail"], createdAt: row["createdAt"], updatedAt: row["updatedAt"])
    }
}
