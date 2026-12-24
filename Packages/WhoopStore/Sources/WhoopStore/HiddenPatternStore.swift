import Foundation
import GRDB

/// One hidden pattern as stored (`hiddenPattern`, GRDB v119): a factor of a day, the outcome `lag` days later, the
/// condition it holds under, the effect the search found and the verdict of the days after the find.
public struct HiddenPatternRow: Equatable, Codable, Sendable {
    public var id: String
    public var feature: String
    public var outcome: String
    public var lag: Int
    public var condition: String?
    /// The mean difference against comparable days, in the outcome's unit.
    public var effect: Double
    /// The same in spreads of the outcome.
    public var standardized: Double
    public var pairs: Int
    public var p: Double
    /// The last day of history the search that first found it read.
    public var foundDay: String
    /// The differences of the factor days after `foundDay`, as a JSON array of numbers.
    public var forward: String
    /// `hypothesis`, `confirmed` or `rejected`.
    public var state: String
    /// Whether the factor is something to try changing; a medication never is.
    public var suggestable: Bool
    public var computedDay: String

    public init(id: String, feature: String, outcome: String, lag: Int, condition: String?, effect: Double,
                standardized: Double, pairs: Int, p: Double, foundDay: String, forward: String, state: String,
                suggestable: Bool, computedDay: String) {
        self.id = id; self.feature = feature; self.outcome = outcome; self.lag = lag; self.condition = condition
        self.effect = effect; self.standardized = standardized; self.pairs = pairs; self.p = p
        self.foundDay = foundDay; self.forward = forward; self.state = state; self.suggestable = suggestable
        self.computedDay = computedDay
    }
}

extension WhoopStore {
    /// Every stored pattern, confirmed first, then open, then rejected; within each the newest find first.
    public func hiddenPatterns() async throws -> [HiddenPatternRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM hiddenPattern
                ORDER BY CASE state WHEN 'confirmed' THEN 0 WHEN 'hypothesis' THEN 1 ELSE 2 END, foundDay DESC, p, id
                """).map { r in
                HiddenPatternRow(id: r["id"], feature: r["feature"], outcome: r["outcome"], lag: r["lag"],
                                 condition: r["condition"], effect: r["effect"], standardized: r["standardized"],
                                 pairs: r["pairs"], p: r["p"], foundDay: r["foundDay"], forward: r["forward"],
                                 state: r["state"], suggestable: (r["suggestable"] as Int) != 0,
                                 computedDay: r["computedDay"])
            }
        }
    }

    /// Replaces every stored pattern with `rows` in one transaction.
    public func replaceHiddenPatterns(_ rows: [HiddenPatternRow]) async throws {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM hiddenPattern")
            for e in rows {
                try db.execute(sql: """
                    INSERT OR REPLACE INTO hiddenPattern
                      (id, feature, outcome, lag, condition, effect, standardized, pairs, p, foundDay, forward, state,
                       suggestable, computedDay)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [e.id, e.feature, e.outcome, e.lag, e.condition, e.effect, e.standardized, e.pairs,
                                     e.p, e.foundDay, e.forward, e.state, e.suggestable ? 1 : 0, e.computedDay])
            }
        }
    }
}
