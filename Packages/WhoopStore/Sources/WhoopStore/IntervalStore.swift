import Foundation
import GRDB

/// The wearer's own interval templates and the laps a guided workout ran (migration v121). Templates are stored as
/// opaque JSON: `StrandCore.IntervalLibrary` decodes them, so the store does not depend on the training model.
///
/// Analysis migration required: no.
public struct StoredWorkoutLap: Equatable, Sendable {
    public let index: Int
    public let kind: String
    public let seconds: Double
    public let meters: Double
    public let skipped: Bool
    public let targetZone: Int?

    public init(index: Int, kind: String, seconds: Double, meters: Double, skipped: Bool, targetZone: Int?) {
        self.index = index; self.kind = kind; self.seconds = seconds; self.meters = meters
        self.skipped = skipped; self.targetZone = targetZone
    }
}

extension WhoopStore {
    /// Every stored template as (id, json), newest change first.
    public func intervalTemplateRows() async throws -> [(id: String, json: String)] {
        try syncRead { db in
            try Row.fetchAll(db, sql: "SELECT id, json FROM intervalTemplate ORDER BY updatedAt DESC, id")
                .map { (id: $0["id"] as String, json: $0["json"] as String) }
        }
    }

    public func saveIntervalTemplate(id: String, json: String, updatedAt: Int) async throws {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO intervalTemplate (id, json, updatedAt) VALUES (?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET json = excluded.json, updatedAt = excluded.updatedAt
                """, arguments: [id, json, updatedAt])
        }
    }

    public func deleteIntervalTemplate(id: String) async throws {
        try syncWrite { db in try db.execute(sql: "DELETE FROM intervalTemplate WHERE id = ?", arguments: [id]) }
    }

    /// Replaces the laps of one workout.
    public func replaceWorkoutLaps(_ laps: [StoredWorkoutLap], key: WorkoutKey) async throws {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM workoutLap WHERE deviceId = ? AND startTs = ? AND sport = ?",
                           arguments: [key.deviceId, key.startTs, key.sport])
            for lap in laps {
                try db.execute(sql: """
                    INSERT INTO workoutLap (deviceId, startTs, sport, idx, kind, seconds, meters, skipped, targetZone)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [key.deviceId, key.startTs, key.sport, lap.index, lap.kind, lap.seconds,
                                     lap.meters, lap.skipped ? 1 : 0, lap.targetZone])
            }
        }
    }

    /// The laps follow their workout onto a new key. Nothing happens when there are none to move.
    public func moveWorkoutLaps(from: WorkoutKey, to: WorkoutKey) async throws {
        guard from != to else { return }
        try syncWrite { db in
            let old: [(any DatabaseValueConvertible)?] = [from.deviceId, from.startTs, from.sport]
            guard try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workoutLap WHERE deviceId = ? AND startTs = ? AND sport = ?",
                                   arguments: StatementArguments(old)) ?? 0 > 0 else { return }
            try db.execute(sql: "DELETE FROM workoutLap WHERE deviceId = ? AND startTs = ? AND sport = ?",
                           arguments: [to.deviceId, to.startTs, to.sport])
            try db.execute(sql: """
                UPDATE workoutLap SET deviceId = ?, startTs = ?, sport = ?
                WHERE deviceId = ? AND startTs = ? AND sport = ?
                """, arguments: [to.deviceId, to.startTs, to.sport, from.deviceId, from.startTs, from.sport])
        }
    }

    public func deleteWorkoutLaps(key: WorkoutKey) async throws {
        try await replaceWorkoutLaps([], key: key)
    }

    public func workoutLaps(key: WorkoutKey) async throws -> [StoredWorkoutLap] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM workoutLap WHERE deviceId = ? AND startTs = ? AND sport = ? ORDER BY idx
                """, arguments: [key.deviceId, key.startTs, key.sport]).map {
                StoredWorkoutLap(index: $0["idx"], kind: $0["kind"], seconds: $0["seconds"], meters: $0["meters"],
                                 skipped: ($0["skipped"] as Int) != 0, targetZone: $0["targetZone"])
            }
        }
    }
}
