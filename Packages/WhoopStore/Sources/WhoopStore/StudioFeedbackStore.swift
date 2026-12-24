import Foundation
import GRDB
import StrandTraining

// MARK: - Training Studio answers (migration v118)
//
// One row per `StudioFeedback`. The id names what the answer is about, so a second answer replaces the first.
//
// Analysis migration required: no. Answers are the wearer's input.

extension WhoopStore {

    /// Stores an answer, replacing the one with the same id. False for an answer outside its kind's values.
    @discardableResult
    public func upsertStudioFeedback(_ feedback: StudioFeedback) async throws -> Bool {
        guard feedback.isValid else { return false }
        try syncWrite { db in
            try db.execute(sql: """
                INSERT OR REPLACE INTO studioFeedback
                  (id, planId, day, kind, sessionId, family, exerciseId, value, createdAt)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: [feedback.id, feedback.planId, feedback.day, feedback.kind.rawValue, feedback.sessionId,
                                 feedback.family?.rawValue, feedback.exerciseId, feedback.value, feedback.createdAt])
        }
        return true
    }

    /// Answers about days from `from` through `to` (yyyy-MM-dd), oldest day first.
    public func studioFeedback(from: String, to: String) async throws -> [StudioFeedback] {
        try syncRead { db in
            try Row.fetchAll(db, sql: "SELECT * FROM studioFeedback WHERE day >= ? AND day <= ? ORDER BY day, id",
                             arguments: [from, to]).compactMap(Self.decodeStudioFeedback)
        }
    }

    /// Every answer about one plan, oldest day first.
    public func studioFeedback(planId: String) async throws -> [StudioFeedback] {
        try syncRead { db in
            try Row.fetchAll(db, sql: "SELECT * FROM studioFeedback WHERE planId = ? ORDER BY day, id",
                             arguments: [planId]).compactMap(Self.decodeStudioFeedback)
        }
    }

    public func deleteStudioFeedback(id: String) async throws {
        try syncWrite { db in try db.execute(sql: "DELETE FROM studioFeedback WHERE id = ?", arguments: [id]) }
    }

    /// A row whose kind this build does not know is left out, not misread.
    private static func decodeStudioFeedback(_ row: Row) -> StudioFeedback? {
        guard let kind = StudioFeedback.Kind(rawValue: row["kind"]) else { return nil }
        let family: String? = row["family"]
        return StudioFeedback(id: row["id"], planId: row["planId"], day: row["day"], kind: kind,
                              sessionId: row["sessionId"], family: family.flatMap(PlannedDay.Family.init(rawValue:)),
                              exerciseId: row["exerciseId"], value: row["value"], createdAt: row["createdAt"])
    }
}
