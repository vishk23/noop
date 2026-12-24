import Foundation
import GRDB

/// One unlock or lock of the wearer's phone as stored. The sleep detector pairs them into spans of phone use
/// (`PhoneUse.spans` in StrandAnalytics) and reads those as wake.
public struct PhoneUseEventRow: Equatable, Sendable {
    public let ts: Int
    public let unlocked: Bool
    public init(ts: Int, unlocked: Bool) { self.ts = ts; self.unlocked = unlocked }
}

/// The phone's unlocks and locks, recorded by the app while it runs. Phone-side evidence that belongs to no
/// strap, so it is kept once for the whole store and every device's analysis of that day is marked changed.
extension WhoopStore {
    /// Record one unlock (`unlocked` true) or lock. The same event twice is kept once.
    public func recordPhoneUse(ts: Int, unlocked: Bool) async throws {
        try syncWrite { db in
            try db.execute(sql: "INSERT OR IGNORE INTO phoneUseEvent (ts, unlocked) VALUES (?, ?)",
                           arguments: [ts, unlocked ? 1 : 0])
            guard db.changesCount > 0 else { return }
            let ids = try String.fetchAll(db, sql: "SELECT id FROM pairedDevice UNION SELECT id FROM device")
            for id in ids where !id.isEmpty {
                try Self.markAnalysisInputsChanged(db, deviceId: id, timestamps: [ts])
            }
        }
    }

    /// Unlocks and locks in `[from, to]`, oldest first.
    public nonisolated func phoneUseEvents(from: Int, to: Int) async throws -> [PhoneUseEventRow] {
        try await asyncRead { db in
            try Row.fetchAll(db, sql: "SELECT ts, unlocked FROM phoneUseEvent WHERE ts >= ? AND ts <= ? ORDER BY ts",
                             arguments: [from, to])
                .map { PhoneUseEventRow(ts: $0["ts"], unlocked: ($0["unlocked"] as Int) != 0) }
        }
    }
}
