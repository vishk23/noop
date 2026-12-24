import Foundation
import GRDB

// MARK: - Coverage of the daily and sleep tables, per source
//
// The coach's inventory ("what do you know about me?") states how far the daily summaries and the nights reach.
// The coach's own reads cannot say it: they are windowed (the loaded days) or limited to one source family (the
// imported sleep union leaves out the nights NOOP computed from a Bluetooth-only strap), and an inventory that says
// "no sleep stored" for a wearer with a year of strap nights is worse than none. These two reads return only keys:
// a source id with its day keys or wake times, never a value.

extension WhoopStore {

    /// The days each source id holds a daily-metric row for, every source in the table.
    public func dailyMetricDaysBySource() async throws -> [String: [String]] {
        try await asyncRead { db in
            var bySource: [String: [String]] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT deviceId, day FROM dailyMetric") {
                let source: String = row["deviceId"]
                bySource[source, default: []].append(row["day"])
            }
            return bySource
        }
    }

    /// The wake time (`endTs`, Unix seconds) of every stored sleep session, per source id.
    public func sleepSessionEndsBySource() async throws -> [String: [Int]] {
        try await asyncRead { db in
            var bySource: [String: [Int]] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT deviceId, endTs FROM sleepSession") {
                let source: String = row["deviceId"]
                bySource[source, default: []].append(row["endTs"])
            }
            return bySource
        }
    }
}
