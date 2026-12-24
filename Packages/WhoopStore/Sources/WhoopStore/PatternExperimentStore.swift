import Foundation
import GRDB

/// One suggestion grown from a hidden pattern and what became of it (`patternExperiment`, GRDB v120): offered, put off,
/// declined with an optional reason, tried as a two-week experiment, judged, then kept as a habit or let go. The id is
/// the pattern's, so one pattern is offered as one suggestion however often the search finds it again.
public struct PatternExperimentRow: Equatable, Codable, Sendable {
    public var id: String
    public var feature: String
    public var outcome: String
    public var lag: Int
    public var condition: String?
    /// True when the suggestion is to do the factor, false to leave it out.
    public var intended: Bool
    /// `offered`, `notNow`, `notForMe`, `running`, `finished`, `kept` or `dropped`.
    public var state: String
    public var offeredDay: String
    public var decidedDay: String?
    public var startDay: String?
    public var endDay: String?
    /// Why it does not suit the wearer, in their words.
    public var reason: String?
    /// `helped`, `noDifference`, `worse` or `tooFewDays` once judged.
    public var verdict: String?
    public var difference: Double?
    public var keptDays: Int?
    public var knownDays: Int?

    public init(id: String, feature: String, outcome: String, lag: Int, condition: String?, intended: Bool,
                state: String, offeredDay: String, decidedDay: String? = nil, startDay: String? = nil,
                endDay: String? = nil, reason: String? = nil, verdict: String? = nil, difference: Double? = nil,
                keptDays: Int? = nil, knownDays: Int? = nil) {
        self.id = id; self.feature = feature; self.outcome = outcome; self.lag = lag; self.condition = condition
        self.intended = intended; self.state = state; self.offeredDay = offeredDay; self.decidedDay = decidedDay
        self.startDay = startDay; self.endDay = endDay; self.reason = reason; self.verdict = verdict
        self.difference = difference; self.keptDays = keptDays; self.knownDays = knownDays
    }
}

extension WhoopStore {
    /// Every suggestion, the newest offer first.
    public func patternExperiments() async throws -> [PatternExperimentRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: "SELECT * FROM patternExperiment ORDER BY offeredDay DESC, id").map { r in
                PatternExperimentRow(id: r["id"], feature: r["feature"], outcome: r["outcome"], lag: r["lag"],
                                     condition: r["condition"], intended: (r["intended"] as Int) != 0, state: r["state"],
                                     offeredDay: r["offeredDay"], decidedDay: r["decidedDay"], startDay: r["startDay"],
                                     endDay: r["endDay"], reason: r["reason"], verdict: r["verdict"],
                                     difference: r["difference"], keptDays: r["keptDays"], knownDays: r["knownDays"])
            }
        }
    }

    /// Writes one suggestion, replacing the stored row of the same id.
    public func upsertPatternExperiment(_ e: PatternExperimentRow) async throws {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT OR REPLACE INTO patternExperiment
                  (id, feature, outcome, lag, condition, intended, state, offeredDay, decidedDay, startDay, endDay, reason,
                   verdict, difference, keptDays, knownDays)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: [e.id, e.feature, e.outcome, e.lag, e.condition, e.intended ? 1 : 0, e.state,
                                 e.offeredDay, e.decidedDay, e.startDay, e.endDay, e.reason, e.verdict, e.difference,
                                 e.keptDays, e.knownDays])
        }
    }
}
