import Foundation
import GRDB

/// Says which analysed days a host's own SQL moved (Android's data access, `CoreSql`).
///
/// Every host write used to mark every device changed, so a live heart rate batch or a "last seen" stamp made the
/// next pass derive the whole window again: both Android testers' logs of 2026-12-03 show every pass reusing no day,
/// for this reason alone. The rules follow the store's own writers, which Apple uses: raw samples mark their own
/// days (`insert`), a sleep session marks its days when it is an input (`upsertSleepSessions`), and a table no day
/// is scored from marks nothing. A statement whose days cannot be read off still marks every device.
///
/// Create it before the first statement of the transaction, `note` each statement, `finish` before the commit.
public struct HostWriteTracker {
    /// Raw samples a day is scored from, as `WhoopStore.insert` marks them.
    static let sampleTables: Set<String> = [
        "hrSample", "rrInterval", "event", "spo2Sample", "skinTempSample", "respSample", "gravitySample",
        "stepSample", "sleepStateSample", "ppgHrSample", "v18AuxSample",
    ]
    /// No raw sample moved, but the next pass must not be skipped as "nothing new": its days are reused unless
    /// their own signature (workouts, strength load, owner) says otherwise.
    static let passTables: Set<String> = [
        "dailyMetric", "workout", "appleDaily", "appleStepHour", "dayOwnership", "dismissedWorkout",
        "dismissedSleep", "liftSession", "liftSet", "liftExercise",
    ]
    /// Read by no day's scoring. Apple's writers mark none of these.
    static let silentTables: Set<String> = [
        "battery", "ppgWaveformSample", "ecgWaveformSample", "whoop4AuxSample", "device", "coachMessage", "journal", "labMarker",
        "liveSession", "metricSeries", "scoreInputProvenance", "liftProgram", "liftProgramItem",
    ]

    private struct Session: Equatable {
        let from: Int, to: Int, content: [DatabaseValue]
    }
    private struct SessionKey: Hashable { let device: String, start: Int }

    private let sessionsBefore: [SessionKey: Session]?
    private var days: [String: Set<Int>] = [:]
    private var everything = false
    private var passOnly = false

    public init(_ db: Database, statements: [String]) throws {
        sessionsBefore = statements.contains { Self.target(of: $0)?.table == "sleepSession" }
            ? try Self.inputSessions(db) : nil
    }

    /// Records one executed statement that changed `changes` rows.
    public mutating func note(sql: String, arguments: [DatabaseValue], changes: Int) {
        guard changes > 0, !everything else { return }
        guard let target = Self.target(of: sql) else { everything = true; return }
        switch target.table {
        case "sleepSession": break // compared as a whole in `finish`
        case let t where Self.silentTables.contains(t): break
        case let t where Self.passTables.contains(t): passOnly = true
        case "pairedDevice":
            // Being seen again or renamed moves no score; everything else here can move which strap owns a day.
            let set = sql.range(of: #"(?i)\bSET\s+(lastSeenAt|nickname)\s*=\s*\?\s+WHERE\b"#, options: .regularExpression)
            if set == nil { passOnly = true }
        case let t where Self.sampleTables.contains(t):
            guard let (device, range) = Self.samples(sql: sql, verb: target.verb, arguments: arguments) else {
                everything = true; return
            }
            for second in stride(from: range.lowerBound, through: range.upperBound, by: 86_400) {
                days[device, default: []].insert(second)
            }
            days[device, default: []].insert(range.upperBound)
        default: everything = true
        }
    }

    /// Marks what the noted statements moved.
    public func finish(_ db: Database) throws {
        if everything { return try WhoopStore.markHostWrite(db) }
        var days = days
        var sessionsMoved = false
        if let before = sessionsBefore {
            let after = try Self.inputSessions(db)
            for key in Set(before.keys).union(after.keys) where before[key] != after[key] {
                for session in [before[key], after[key]].compactMap({ $0 }) {
                    days[key.device, default: []].formUnion([session.from, session.to])
                    sessionsMoved = true
                }
            }
        }
        for (device, timestamps) in days {
            try WhoopStore.markAnalysisInputsChanged(db, deviceId: device, timestamps: timestamps)
        }
        if passOnly, days.isEmpty, !sessionsMoved { try WhoopStore.bumpSensorWriteSeq(db) }
    }

    // MARK: Reading a statement

    enum Verb { case insert, update, delete }

    private static let targetPattern = try? NSRegularExpression(pattern:
        #"(?i)^\s*(INSERT(?:\s+OR\s+\w+)?\s+INTO|REPLACE\s+INTO|UPDATE(?:\s+OR\s+\w+)?|DELETE\s+FROM)\s+[`"]?(\w+)[`"]?"#)

    /// The table a writing statement targets; nil for a statement this does not read.
    static func target(of sql: String) -> (verb: Verb, table: String)? {
        guard let regex = targetPattern,
              let match = regex.firstMatch(in: sql, range: NSRange(sql.startIndex..., in: sql)),
              let verbRange = Range(match.range(at: 1), in: sql),
              let tableRange = Range(match.range(at: 2), in: sql) else { return nil }
        let verb = sql[verbRange].uppercased()
        return (verb.hasPrefix("UPDATE") ? .update : verb.hasPrefix("DELETE") ? .delete : .insert, String(sql[tableRange]))
    }

    /// The device and seconds a sample statement names, or nil when it names none (a whole-device delete, a re-key).
    static func samples(sql: String, verb: Verb, arguments: [DatabaseValue]) -> (String, ClosedRange<Int>)? {
        switch verb {
        case .insert:
            // `… (deviceId, ts, …) VALUES (?, ?, …)`, one row per statement, as `gen_core_dao.py` writes them.
            guard let open = sql.firstIndex(of: "("), let close = sql[open...].firstIndex(of: ")") else { return nil }
            let columns = sql[sql.index(after: open)..<close].split(separator: ",")
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " `\"\n\t")) }
            guard sql[close...].range(of: #"(?i)^\)\s*VALUES\s*\(\s*\?(\s*,\s*\?)*\s*\)"#, options: .regularExpression) != nil,
                  columns.count == arguments.count,
                  let d = columns.firstIndex(of: "deviceId"), let t = columns.firstIndex(of: "ts"),
                  let device = String.fromDatabaseValue(arguments[d]), let ts = Int.fromDatabaseValue(arguments[t])
            else { return nil }
            return (device, ts...ts)
        case .update, .delete:
            guard let place = sql.range(of: "WHERE", options: .caseInsensitive) else { return nil }
            // A re-key sets the device, which moves every one of its days.
            guard sql[..<place.lowerBound].range(of: "deviceId", options: .caseInsensitive) == nil else { return nil }
            func value(_ condition: String) -> DatabaseValue? {
                guard let found = sql.range(of: "(?i)(?<![\\w.])(?:\\w+\\.)?\(condition)\\s*\\?", options: .regularExpression,
                                            range: place.upperBound..<sql.endIndex) else { return nil }
                let index = sql[..<found.upperBound].filter { $0 == "?" }.count - 1
                return arguments.indices.contains(index) ? arguments[index] : nil
            }
            guard let device = value("deviceId\\s*=").flatMap(String.fromDatabaseValue) else { return nil }
            if let ts = value("ts\\s*=").flatMap(Int.fromDatabaseValue) { return (device, ts...ts) }
            if let from = value("ts\\s*>=").flatMap(Int.fromDatabaseValue),
               let to = value("ts\\s*<=").flatMap(Int.fromDatabaseValue), from <= to { return (device, from...to) }
            return nil
        }
    }

    /// The sessions scoring reads as inputs: every imported one, and a computed one the wearer corrected.
    private static func inputSessions(_ db: Database) throws -> [SessionKey: Session] {
        var out: [SessionKey: Session] = [:]
        let rows = try Row.fetchCursor(db, sql: """
            SELECT deviceId, startTs, endTs, efficiency, restingHr, avgHrv, stagesJSON, userEdited,
                   startTsAdjusted, stagingSparse
            FROM sleepSession WHERE deviceId NOT LIKE '%-noop' OR userEdited <> 0
            """)
        while let row = try rows.next() {
            let start: Int = row["startTs"]
            out[SessionKey(device: row["deviceId"], start: start)] =
                Session(from: row["startTsAdjusted"] ?? start, to: row["endTs"], content: Array(row.databaseValues))
        }
        return out
    }
}
