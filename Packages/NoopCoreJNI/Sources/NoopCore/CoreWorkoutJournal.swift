import Foundation
import StrandCore
import WhoopProtocol

/// Android's running workout (#529) in the core's `ActiveWorkoutJournal`, the files iOS keeps it in: a small header
/// replaced atomically and an append-only sample log, so a store costs the same an hour into a session as in its
/// first minute. Android wrote the whole snapshot into SharedPreferences on every sample before.
///
/// Android sends only what is new: `from` is how many samples the core already holds for this workout, `samples`
/// the ones after them. The core keeps the last stored snapshot per folder in memory to join them; when it cannot
/// (a relaunch, another workout, a gap) it answers `resend` and Android sends everything. No store needed, so a
/// workout is kept even while the database is closed.
///
/// - `workout.journal.store` {dir, from, startMs, sport, deviceId, avgHr, peakHr, liveStrain, pausedAtMs?,
///   pausedDurationMs, samples: [[ts, bpm]]} → {stored: n} | {resend: true} | {error}
/// - `workout.journal.load` {dir, legacy?} → {snapshot?, removeLegacy}; `legacy` is the snapshot an older Android
///   build kept in SharedPreferences, moved into the journal here; the key may go only when `removeLegacy`.
/// - `workout.journal.clear` {dir} → {ok}
public enum CoreWorkoutJournal {

    /// The snapshot as Android holds it: milliseconds, and one strap for every sample.
    struct Wire: Codable, Equatable {
        var startMs: Int64
        var sport: String
        var deviceId: String?
        var avgHr: Int
        var peakHr: Int
        var liveStrain: Double
        var pausedAtMs: Int64?
        var pausedDurationMs: Int64
        var samples: [[Int]]
    }

    struct Loaded: Encodable {
        var snapshot: Wire?
        var removeLegacy: Bool
    }

    private final class Entry {
        let journal: ActiveWorkoutJournal
        var last: ActiveWorkoutSnapshot?
        init(directory: URL) { journal = ActiveWorkoutJournal(directory: directory) }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var entries: [String: Entry] = [:]

    static func run(_ op: String, _ args: [String: Any]) -> String? {
        guard op.hasPrefix("workout.journal.") else { return nil }
        guard let dir = args["dir"] as? String, !dir.isEmpty else { return #"{"error":"invalid"}"# }
        lock.lock()
        defer { lock.unlock() }
        let entry = entries[dir] ?? Entry(directory: URL(fileURLWithPath: dir, isDirectory: true))
        entries[dir] = entry
        switch op {
        case "workout.journal.store":
            return store(args, in: entry)
        case "workout.journal.load":
            let loaded = load(legacy: args["legacy"] as? String, in: entry)
            return CoreRead.json(loaded)
        case "workout.journal.clear":
            entry.journal.clear()
            entry.last = nil
            return #"{"ok":true}"#
        default:
            return nil
        }
    }

    /// Drops what the process holds in memory, as a relaunch does; the files stay. For tests.
    static func forgetAll() {
        lock.lock()
        entries = [:]
        lock.unlock()
    }

    private static func store(_ args: [String: Any], in entry: Entry) -> String {
        func int64(_ key: String) -> Int64? { (args[key] as? NSNumber)?.int64Value }
        guard let startMs = int64("startMs"), startMs > 0 else { return #"{"error":"invalid"}"# }
        let samples = ((args["samples"] as? [[NSNumber]]) ?? []).compactMap { pair -> HRSample? in
            pair.count == 2 ? HRSample(ts: pair[0].intValue, bpm: pair[1].intValue) : nil
        }
        let from = (args["from"] as? NSNumber)?.intValue ?? 0
        var snapshot = core(Wire(startMs: startMs, sport: args["sport"] as? String ?? "",
                                 deviceId: args["deviceId"] as? String,
                                 avgHr: (args["avgHr"] as? NSNumber)?.intValue ?? 0,
                                 peakHr: (args["peakHr"] as? NSNumber)?.intValue ?? 0,
                                 liveStrain: (args["liveStrain"] as? NSNumber)?.doubleValue ?? 0,
                                 pausedAtMs: int64("pausedAtMs"), pausedDurationMs: int64("pausedDurationMs") ?? 0,
                                 samples: []))
        if from == 0 {
            snapshot.samples = samples
        } else {
            // Join only onto exactly what this process stored last for the same workout.
            guard let last = entry.last, last.startSec == snapshot.startSec, last.exactStart == snapshot.exactStart,
                  last.samples.count == from else { return #"{"resend":true}"# }
            snapshot.samples = last.samples + samples
        }
        entry.journal.store(snapshot)
        entry.last = snapshot
        return #"{"stored":\#(snapshot.samples.count)}"#
    }

    private static func load(legacy: String?, in entry: Entry) -> Loaded {
        // An older build's line is read here and handed to the journal's own migration as the blob Apple's older
        // builds wrote, so both phones follow one rule for when the key may go. A line that does not decode is
        // passed as bytes that cannot either, which drops the key.
        let blob: Data? = legacy.flatMap { line in
            guard !line.isEmpty else { return nil }
            return androidLegacy(line).flatMap(ActiveWorkoutSnapshot.encodeLegacy) ?? Data(line.utf8)
        }
        let result = entry.journal.load(migratingLegacy: blob)
        entry.last = nil
        return Loaded(snapshot: result.snapshot.map(wire), removeLegacy: result.removeLegacy)
    }

    /// Android's milliseconds onto the core's snapshot: whole seconds where the type keeps seconds, the exact
    /// instant beside them, so nothing is rounded away.
    static func core(_ w: Wire) -> ActiveWorkoutSnapshot {
        ActiveWorkoutSnapshot(
            startSec: Int(w.startMs / 1000), sport: w.sport,
            samples: w.samples.compactMap { $0.count == 2 ? HRSample(ts: $0[0], bpm: $0[1]) : nil },
            avgHr: w.avgHr, peakHr: w.peakHr, liveStrain: w.liveStrain, gpsEnabled: false,
            pausedAtSec: w.pausedAtMs.map { Int($0 / 1000) }, pausedDurationSec: Int(w.pausedDurationMs / 1000),
            exactStart: Date(timeIntervalSince1970: Double(w.startMs) / 1000),
            exactPausedAt: w.pausedAtMs.map { Date(timeIntervalSince1970: Double($0) / 1000) },
            exactPausedDuration: Double(w.pausedDurationMs) / 1000, deviceId: w.deviceId)
    }

    static func wire(_ s: ActiveWorkoutSnapshot) -> Wire {
        func ms(_ date: Date?) -> Int64? { date.map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) } }
        return Wire(startMs: ms(s.exactStart) ?? Int64(s.startSec) * 1000, sport: s.sport, deviceId: s.deviceId,
                    avgHr: s.avgHr, peakHr: s.peakHr, liveStrain: s.liveStrain,
                    pausedAtMs: ms(s.exactPausedAt) ?? s.pausedAtSec.map { Int64($0) * 1000 },
                    pausedDurationMs: s.exactPausedDuration.map { Int64(($0 * 1000).rounded()) }
                        ?? Int64(s.pausedDurationSec ?? 0) * 1000,
                    samples: s.samples.map { [$0.ts, $0.bpm] })
    }

    /// The line format older Android builds kept in SharedPreferences (`ActiveWorkoutPersistence.encode`): a header
    /// `v1␟startMs␟avgHr␟peakHr␟liveStrain␟sport␟deviceId[␟pausedAtMs␟pausedDurationMs]`, then one `ts,bpm` record
    /// per sample, records split by ␞. nil when the header cannot describe a workout; a torn or implausible sample
    /// is skipped. The bounds are the journal's own (`sanitized`).
    static func androidLegacy(_ raw: String) -> ActiveWorkoutSnapshot? {
        let records = raw.components(separatedBy: "\u{1E}")
        guard let header = records.first?.components(separatedBy: "\u{1F}"), header.count >= 7, header[0] == "v1",
              let startMs = Int64(header[1]), startMs > 0, let avgHr = Int(header[2]), let peakHr = Int(header[3]),
              let liveStrain = Double(header[4]) else { return nil }
        let deviceId = header[6]
        guard !deviceId.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let samples: [[Int]] = records.dropFirst().compactMap { record in
            let parts = record.components(separatedBy: ",")
            guard parts.count == 2, let ts = Int(parts[0]), let bpm = Int(parts[1]) else { return nil }
            return [ts, bpm]
        }
        let pausedAt = header.count > 7 ? Int64(header[7]).flatMap { $0 > 0 ? $0 : nil } : nil
        let pausedFor = header.count > 8 ? Int64(header[8]).map { max(0, $0) } ?? 0 : 0
        return core(Wire(startMs: startMs, sport: header[5], deviceId: deviceId, avgHr: avgHr, peakHr: peakHr,
                         liveStrain: liveStrain, pausedAtMs: pausedAt, pausedDurationMs: pausedFor,
                         samples: samples)).sanitized()
    }
}
